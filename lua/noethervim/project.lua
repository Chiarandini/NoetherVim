--- What project a file belongs to: its root, the interpreter or package
--- manager it uses, the version-managed tool for its directory.
---
--- One place, because several things ask the same question. Running, the test
--- runner, the debugger and the language server each had a rule of their own
--- for finding Python, and a `uv` project could be fine in the editor and
--- fail to run.
---
--- Runtime, so core and bundles may both ask. It loads no plugin: what a
--- plugin knows (the environment picked with :VenvSelect) arrives through
--- `opts.interpreters` on NoetherVim's spec, by filetype.
---
--- Every function takes a path, not a buffer: two projects can be open in
--- one session.

local M = {}

local uv = vim.uv

--- The environment active in the shell that started Neovim. Read once, by
--- setup(): :VenvSelect changes these variables for the whole process, and
--- its choice for one project says nothing about another.
---@type { VIRTUAL_ENV?: string, CONDA_PREFIX?: string }
M.shell = {}

function M.capture()
  local conda = vim.env.CONDA_PREFIX
  -- `base` is on in every shell of many conda installs; nobody chose it.
  if vim.env.CONDA_DEFAULT_ENV == "base" then conda = nil end
  M.shell = { VIRTUAL_ENV = vim.env.VIRTUAL_ENV, CONDA_PREFIX = conda }
end

-- ── Files ────────────────────────────────────────────────────────────

---@param path string
---@return string? text nil when it cannot be read
function M.read(path)
  local fd = io.open(path, "r")
  if not fd then return nil end
  local text = fd:read("*a")
  fd:close()
  return text
end

---@param path string
---@return table? value nil when it cannot be read as JSON
function M.json(path)
  local ok, value = pcall(vim.json.decode, M.read(path) or "", { luanil = { object = true, array = true } })
  return ok and type(value) == "table" and value or nil
end

---@param ... string
---@return string? path the joined path, when something is there
function M.exists(...)
  local path = vim.fs.joinpath(...)
  return uv.fs_stat(path) and path or nil
end

--- The directory of `path`: itself, when it is one.
---@param path string
---@return string
function M.dir(path)
  -- Absolute: the walks upward end at "/", and never at ".".
  path = vim.fs.abspath(vim.fs.normalize(path))
  local stat = uv.fs_stat(path)
  return stat and stat.type == "directory" and path or vim.fs.dirname(path)
end

--- The nearest directory at or above `path` holding one of `markers`.
---@param path string
---@param markers string[]
---@return string? dir, string? marker
function M.up(path, markers)
  local dir = M.dir(path)
  while dir do
    for _, name in ipairs(markers) do
      if uv.fs_stat(dir .. "/" .. name) then return dir, name end
    end
    local parent = vim.fs.dirname(dir)
    if parent == dir then return nil end
    dir = parent
  end
end

--- Where a search upward for something the project owns has to stop: the
--- repository's root, or below the home directory.
---@param path string
---@return fun(dir: string): boolean last
local function boundary(path)
  local repo = M.up(path, { ".git" })
  local home = vim.fs.normalize(uv.os_homedir() or "/")
  return function(dir)
    return dir == repo or dir == home or vim.fs.dirname(dir) == home or vim.fs.dirname(dir) == dir
  end
end

--- The directories at or above `path` holding one of `markers`, the nearest
--- first, as far as what is above can belong to the same project.
---@param path string
---@param markers string[]
---@return fun(): string? dir
function M.climb(path, markers)
  local last, dir = boundary(path), M.dir(path) ---@type fun(dir: string): boolean, string?
  return function()
    while dir do
      local at = dir
      dir = not last(at) and vim.fs.dirname(at) or nil
      for _, name in ipairs(markers) do
        if M.exists(at, name) then return at end
      end
    end
  end
end

--- Whether a file is a library's, by where the package managers put them.
---@param path string
---@return boolean
function M.library(path)
  for _, part in ipairs({ "/node_modules/", "/site-packages/", "/.venv/", "/.cargo/registry/", "/go/pkg/mod/" }) do
    if path:find(part, 1, true) then return true end
  end
  return false
end

-- ── Version managers ─────────────────────────────────────────────────

--- Ones that manage every tool, then ones for a single tool. All answer
--- `<manager> which <tool>` for the directory they are asked in.
local GENERAL = { "mise", "asdf" }
local SINGLE = { python3 = "pyenv", python = "pyenv", ruby = "rbenv", node = "nodenv", go = "goenv" }

local tools = {} ---@type table<string, { path: string, at: integer }>

--- `bin` as the version manager governing `dir` resolves it: a full path,
--- or `bin` itself when none does. Remembered for a few seconds, which
--- spares one action from asking twice: you may switch versions at any time.
---@param bin string
---@param dir string
---@return string
function M.tool(bin, dir)
  local key = bin .. "\0" .. dir
  if tools[key] and uv.now() - tools[key].at < 5000 then return tools[key].path end
  local found = bin
  for _, manager in ipairs({ GENERAL[1], GENERAL[2], SINGLE[bin] }) do
    if vim.fn.executable(manager) == 1 then
      local ok, r = pcall(function()
        -- Offline: the answer is on this disk, and mise looks online for any
        -- tool of its configuration that is not installed, 3 seconds each time.
        return vim.system({ manager, "which", bin }, { cwd = dir, text = true, env = { MISE_OFFLINE = "1" } }):wait(3000)
      end)
      local out = ok and r.code == 0 and vim.trim(r.stdout or "") or ""
      if out ~= "" then
        found = out
        break
      end
    end
  end
  tools[key] = { path = found, at = uv.now() }
  return found
end

-- ── Python ───────────────────────────────────────────────────────────

M.PYTHON = { "pyproject.toml", "uv.lock", "poetry.lock", "Pipfile", "requirements.txt", "setup.py", "setup.cfg",
  "environment.yml", "environment.yaml", "pixi.toml", ".venv", "venv" }

--- The interpreter of the environment directory `env`, or of the directory
--- a `.venv` file names (PEP 832). A link to a Python that has been removed
--- counts: the environment is the project's all the same, and running in
--- another without a word would be worse than failing.
---@param env string
---@return string? python, string? dir
local function env_python(env)
  local stat = uv.fs_stat(env)
  if not stat then return nil end
  if stat.type == "file" then
    local target = vim.trim((M.read(env) or ""):match("^[^\r\n]*") or "")
    if target == "" then return nil end
    env = vim.fs.normalize(target:sub(1, 1) == "/" and target or vim.fs.joinpath(vim.fs.dirname(env), target))
  end
  for _, exe in ipairs({ "/bin/python", "/Scripts/python.exe" }) do
    if uv.fs_lstat(env .. exe) then return env .. exe, env end
  end
end

--- What the environment.yml at `root` calls its environment.
---@param root string
---@return string? name, string? file
function M.conda_name(root)
  for _, file in ipairs({ "environment.yml", "environment.yaml" }) do
    local text = M.read(root .. "/" .. file)
    if text then return ("\n" .. text):match("\nname:%s*[\"']?([%w_.-]+)"), file end
  end
end

---@class noethervim.Python
---@field exe string the interpreter
---@field env? string the environment's directory; nil for one that belongs to the system
---@field name string what to call it: `.venv`, a conda environment, `system`
---@field source "picked"|"project"|"shell"|"conda"|"poetry"|"pipenv"|"system"
---@field root? string the project's directory
---@field manager? "uv"|"poetry"|"pipenv"|"pdm"|"hatch"|"pixi"|"conda"|"pip" how the project manages it
---@field pending? boolean poetry or pipenv has been asked and has not answered
---@field missing? boolean the project expects an environment and has none yet

--- Which tool manages the Python project at `root`, by its files.
---@param root string
---@return string?
local function python_manager(root)
  local toml = M.read(root .. "/pyproject.toml") or ""
  -- A member of a uv workspace need not say so itself.
  if M.exists(root, "uv.lock") or toml:find("%[tool%.uv[%].]")
    or toml ~= "" and M.workspace(root, "pyproject.toml", "[tool.uv.workspace]") ~= root then return "uv" end
  if M.exists(root, "poetry.lock") or toml:find("%[tool%.poetry[%].]") then return "poetry" end
  if M.exists(root, "pdm.lock") or toml:find("%[tool%.pdm[%].]") then return "pdm" end
  if M.exists(root, "pixi.toml") or M.exists(root, "pixi.lock") or toml:find("%[tool%.pixi[%].]") then return "pixi" end
  if toml:find("%[tool%.hatch%.envs[%].]") then return "hatch" end
  if M.exists(root, "Pipfile") then return "pipenv" end
  if M.exists(root, "environment.yml") or M.exists(root, "environment.yaml") then return "conda" end
  -- `uv init` writes no table of its own; .python-version beside a
  -- pyproject.toml is what it leaves, and uv installed is what runs it.
  if toml ~= "" and M.exists(root, ".python-version") and vim.fn.executable("uv") == 1 then return "uv" end
  if toml ~= "" or M.exists(root, "requirements.txt") or M.exists(root, "setup.py") then return "pip" end
end

--- The environment that the environment.yml at `root` describes, where conda
--- has made it. conda writes each one it makes into a list in the home
--- directory; nothing in the project says where it is.
---@param root string
---@return string? exe, string? env
local function conda_env(root)
  local name = M.conda_name(root)
  for env in (name and M.read(uv.os_homedir() .. "/.conda/environments.txt") or ""):gmatch("[^\r\n]+") do
    if vim.fs.basename(env) == name then
      local exe, dir = env_python(env)
      if exe then return exe, dir end
    end
  end
end

--- What a slow manager was asked. `exe` false: there is no environment.
---@class noethervim.project.Asked
---@field exe? string|false
---@field stamp string  the project's files when it was asked
---@field at integer
---@field waiting? fun()[]

---@type table<string, noethervim.project.Asked>  by project
local asked = {}
local ASK = {
  poetry = { "poetry", "env", "info", "--executable" },
  pipenv = { "pipenv", "--py" },
}

--- Ask `manager` where the environment of `root` is, once, and again when
--- the project's files change. Answers later; `asked[root]` holds it.
---@param root string
---@param manager string
---@return noethervim.project.Asked
local function ask(root, manager)
  local stamp = ""
  for _, f in ipairs({ "pyproject.toml", "poetry.lock", "Pipfile", "Pipfile.lock" }) do
    local stat = uv.fs_stat(root .. "/" .. f)
    stamp = stamp .. (stat and stat.mtime.sec or 0) .. ","
  end
  local entry = asked[root]
  -- "No environment" is asked again after a while: making one changes no file.
  if entry and entry.stamp == stamp and not (entry.exe == false and uv.now() - entry.at > 5000) then return entry end
  entry = { stamp = stamp, at = uv.now(), waiting = {} }
  asked[root] = entry
  local function done(exe)
    entry.exe = exe
    entry.at = uv.now()
    local waiting = entry.waiting or {}
    entry.waiting = nil
    for _, fn in ipairs(waiting) do fn() end
  end
  if vim.fn.executable(manager) ~= 1 then
    done(false)
    return entry
  end
  -- Not under an environment :VenvSelect exported: both would answer with it.
  vim.system(ASK[manager], { cwd = root, text = true, timeout = 20000,
    env = { VIRTUAL_ENV = M.shell.VIRTUAL_ENV or "", PIPENV_IGNORE_VIRTUALENVS = "1" } },
    vim.schedule_wrap(function(r)
      local out = vim.trim(r.stdout or "")
      done(r.code == 0 and out ~= "" and uv.fs_stat(out) and out or false)
    end))
  return entry
end

--- The Python for `path`. First match wins:
---   1. the environment you picked for it (:VenvSelect)
---   2. the project's own: `.venv` or `venv` at or above it, pixi's
---   3. the one active in the shell that started Neovim (not for a uv
---      project: uv ignores it there, and so would `uv run`)
---   4. what poetry or pipenv report
---   5. the version manager's, then `python3`
--- The project's own comes before the shell's: a Neovim started inside
--- project A's environment would otherwise run project B in it.
---@param path string
---@return noethervim.Python
function M.python(path)
  local root = M.up(path, M.PYTHON)
  local manager = root and python_manager(root)

  local contributed = (require("noethervim")._host.interpreters or {}).python
  local picked = contributed and contributed(path)
  if picked and uv.fs_stat(picked) then
    local env = vim.fs.dirname(vim.fs.dirname(picked))
    return { exe = picked, env = env, name = vim.fs.basename(env), source = "picked", root = root, manager = manager }
  end

  local last = boundary(path)
  local dir = M.dir(path)
  while dir do
    for _, name in ipairs({ ".venv", "venv", ".pixi/envs/default" }) do
      local exe, env = env_python(dir .. "/" .. name)
      if exe then
        return { exe = exe, env = env, name = name:sub(1, 5) == ".pixi" and "pixi" or name, source = "project",
          root = root or dir, manager = manager }
      end
    end
    if last(dir) then break end
    dir = vim.fs.dirname(dir)
  end

  if root and manager == "conda" then
    local exe, env = conda_env(root)
    if exe and env then
      return { exe = exe, env = env, name = vim.fs.basename(env), source = "conda", root = root, manager = manager }
    end
  end

  for _, var in ipairs(manager ~= "uv" and { "VIRTUAL_ENV", "CONDA_PREFIX" } or {}) do
    local exe, env = env_python(M.shell[var] or "")
    if exe and env then
      return { exe = exe, env = env, name = vim.fs.basename(env), source = "shell", root = root, manager = manager }
    end
  end

  local fallback = { exe = M.tool("python3", M.dir(path)), name = "system", source = "system", root = root,
    manager = manager, missing = manager ~= nil }
  if root and manager and ASK[manager] then
    local entry = ask(root, manager)
    if entry.exe then
      local env = vim.fs.dirname(vim.fs.dirname(entry.exe --[[@as string]]))
      return { exe = entry.exe --[[@as string]], env = env, name = manager, source = manager, root = root, manager = manager }
    end
    fallback.pending = entry.exe == nil
  end
  return fallback
end

--- Call `fn` with the Python for `path`, once poetry or pipenv has answered
--- when they had to be asked. At once otherwise.
---@param path string
---@param fn fun(python: noethervim.Python)
function M.python_async(path, fn)
  local python = M.python(path)
  local entry = python.pending and asked[python.root]
  if not entry or not entry.waiting then return fn(python) end
  table.insert(entry.waiting, function() fn(M.python(path)) end)
end

-- ── JavaScript ───────────────────────────────────────────────────────

local LOCKS = {
  { "pnpm-lock.yaml", "pnpm" }, { "yarn.lock", "yarn" }, { "bun.lock", "bun" }, { "bun.lockb", "bun" },
  { "package-lock.json", "npm" },
}

--- The package manager of the package at `root`: package.json's
--- `packageManager`, else the nearest lockfile (a workspace keeps it above
--- its packages), else npm.
---@param root string
---@return "npm"|"pnpm"|"yarn"|"bun"
function M.package_manager(root)
  local last = boundary(root)
  local dir = root ---@type string?
  while dir do
    local pkg = M.package(dir)
    local named = pkg and type(pkg.packageManager) == "string" and pkg.packageManager:match("^(%a+)@")
    if named == "npm" or named == "pnpm" or named == "yarn" or named == "bun" then return named end
    for _, lock in ipairs(LOCKS) do
      if M.exists(dir, lock[1]) then return lock[2] end
    end
    if last(dir) then break end
    dir = vim.fs.dirname(dir)
  end
  return "npm"
end

local SKIP = { node_modules = true, target = true, build = true, dist = true, __pycache__ = true, venv = true }

--- The first file below `dir` with one of these names, past the directories
--- that hold what was built or installed.
---@param dir string
---@param names string[]
---@return string?
function M.find(dir, names)
  local wanted = {}
  for _, name in ipairs(names) do wanted[name] = true end
  for path, kind in vim.fs.dir(dir, { depth = 8, skip = function(d)
    local name = vim.fs.basename(d)
    if SKIP[name] or name:sub(1, 1) == "." then return false end
  end }) do
    if kind == "file" and wanted[vim.fs.basename(path)] then return vim.fs.normalize(dir .. "/" .. path) end
  end
end

--- package.json at `root`, decoded.
---@param root string
---@return table?
function M.package(root)
  local text = M.read(root .. "/package.json")
  local ok, pkg = pcall(vim.json.decode, text or "")
  return ok and type(pkg) == "table" and pkg or nil
end

--- `name` from the nearest node_modules/.bin at or above `path`.
---@param path string
---@param name string
---@return string?
function M.node_bin(path, name)
  local dir = M.up(path, { "node_modules/.bin/" .. name })
  return dir and (dir .. "/node_modules/.bin/" .. name) or nil
end

-- ── Root ─────────────────────────────────────────────────────────────

--- The root of the project a file of filetype `ft` belongs to: the nearest
--- marker of its own language, so a Python script under a package.json is not
--- a JavaScript project's. Falls back to the repository.
---@param path string
---@param ft string
---@return string?
function M.root(path, ft)
  local lang = require("noethervim.language").get(ft)
  if lang and lang.root then
    local root = lang.root(path)
    if root then return root end
  end
  return (M.up(path, { ".git" }))
end

--- The directory of a workspace above the package at `root`: the nearest one
--- whose `file` has the line `header`, or `root` itself.
---@param root string
---@param file string  `Cargo.toml`
---@param header string  `[workspace]`
---@return string top, string? text  of its file, when there is a workspace
function M.workspace(root, file, header)
  for dir in M.climb(root, { file }) do
    local text = M.read(dir .. "/" .. file)
    if text and ("\n" .. text):find("\n%s*" .. vim.pesc(header)) then return dir, text end
  end
  return root
end

--- What a package is called in its file.
---@param dir string
---@param file string
---@param header string  `[project]`
---@return string?
function M.toml_name(dir, file, header)
  return ("\n" .. (M.read(dir .. "/" .. file) or "")):match("\n%s*" .. vim.pesc(header) .. ".-\n%s*name%s*=%s*[\"']([^\"']+)")
end

--- A package, and the whole it is in when that is something else.
---@param name string
---@param whole? string
---@param what? string  "workspace" by default
---@return string
function M.described(name, whole, what)
  return whole and ("%s, in the %s %s"):format(name, what or "workspace", whole) or name
end

--- The packages a workspace names: `members = ["crates/*", "tool"]`.
---@param top string
---@param text string  of its file, from the header on
---@param file string
---@return string[] dirs
function M.members(top, text, file)
  local out = {}
  for glob in (text:match("\n%s*members%s*=%s*%[(.-)%]") or ""):gsub("#[^\n]*", ""):gmatch("[\"']([^\"']+)[\"']") do
    for _, found in ipairs(vim.fn.glob(vim.fn.escape(top, "[]*?") .. "/" .. glob .. "/" .. file, true, true)) do
      out[#out + 1] = vim.fs.dirname(vim.fs.normalize(found))
    end
  end
  return out
end

--- Where the project as a whole begins: a workspace, for a package of one.
---@param path string
---@param ft string
---@return string?
function M.top(path, ft)
  local lang = require("noethervim.language").get(ft)
  return lang and lang.top and lang.top(path) or M.root(path, ft)
end

return M
