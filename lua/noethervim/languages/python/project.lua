--- What NoetherVim knows of Python projects: which interpreter is a file's,
--- what manages it, and how a file is started. Running, the tests, the
--- debugger and the language server all ask here. Each had a rule of its own
--- once, and a `uv` project could be fine in the editor and fail to run.
---
--- It loads no plugin: what a plugin knows (the environment picked with
--- :VenvSelect) arrives through `opts.interpreters` on NoetherVim's spec.

local project = require("noethervim.project")
local uv = vim.uv

local M = {}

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
    local target = vim.trim((project.read(env) or ""):match("^[^\r\n]*") or "")
    if target == "" then return nil end
    env = vim.fs.normalize(target:sub(1, 1) == "/" and target or vim.fs.joinpath(vim.fs.dirname(env), target))
  end
  for _, exe in ipairs({ "/bin/python", "/Scripts/python.exe" }) do
    if uv.fs_lstat(env .. exe) then return env .. exe, env end
  end
end

--- The project `path` is in.
---@param path string
---@return string?
function M.root(path) return (project.up(path, M.PYTHON)) end

--- What the environment.yml at `root` calls its environment.
---@param root string
---@return string? name, string? file
function M.conda_name(root)
  for _, file in ipairs({ "environment.yml", "environment.yaml" }) do
    local text = project.read(root .. "/" .. file)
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
  local toml = project.read(root .. "/pyproject.toml") or ""
  -- A member of a uv workspace need not say so itself.
  if project.exists(root, "uv.lock") or toml:find("%[tool%.uv[%].]")
    or toml ~= "" and project.workspace(root, "pyproject.toml", "[tool.uv.workspace]") ~= root then return "uv" end
  if project.exists(root, "poetry.lock") or toml:find("%[tool%.poetry[%].]") then return "poetry" end
  if project.exists(root, "pdm.lock") or toml:find("%[tool%.pdm[%].]") then return "pdm" end
  if project.exists(root, "pixi.toml") or project.exists(root, "pixi.lock") or toml:find("%[tool%.pixi[%].]") then return "pixi" end
  if toml:find("%[tool%.hatch%.envs[%].]") then return "hatch" end
  if project.exists(root, "Pipfile") then return "pipenv" end
  if project.exists(root, "environment.yml") or project.exists(root, "environment.yaml") then return "conda" end
  -- `uv init` writes no table of its own; .python-version beside a
  -- pyproject.toml is what it leaves, and uv installed is what runs it.
  if toml ~= "" and project.exists(root, ".python-version") and vim.fn.executable("uv") == 1 then return "uv" end
  if toml ~= "" or project.exists(root, "requirements.txt") or project.exists(root, "setup.py") then return "pip" end
end

--- The environment that the environment.yml at `root` describes, where conda
--- has made it. conda writes each one it makes into a list in the home
--- directory; nothing in the project says where it is.
---@param root string
---@return string? exe, string? env
local function conda_env(root)
  local name = M.conda_name(root)
  for env in (name and project.read(uv.os_homedir() .. "/.conda/environments.txt") or ""):gmatch("[^\r\n]+") do
    if vim.fs.basename(env) == name then
      local exe, dir = env_python(env)
      if exe then return exe, dir end
    end
  end
end

--- What a slow manager was asked. `exe` false: there is no environment.
---@class noethervim.python.Asked
---@field exe? string|false
---@field stamp string  the project's files when it was asked
---@field at integer
---@field waiting? fun()[]

---@type table<string, noethervim.python.Asked>  by project
local asked = {}
local ASK = {
  poetry = { "poetry", "env", "info", "--executable" },
  pipenv = { "pipenv", "--py" },
}

--- Ask `manager` where the environment of `root` is, once, and again when
--- the project's files change. Answers later; `asked[root]` holds it.
---@param root string
---@param manager string
---@return noethervim.python.Asked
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
    env = { VIRTUAL_ENV = project.shell.VIRTUAL_ENV or "", PIPENV_IGNORE_VIRTUALENVS = "1" } },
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
function M.find(path)
  local root = M.root(path)
  local manager = root and python_manager(root)

  local contributed = (require("noethervim")._host.interpreters or {}).python
  local picked = contributed and contributed(path)
  if picked and uv.fs_stat(picked) then
    local env = vim.fs.dirname(vim.fs.dirname(picked))
    return { exe = picked, env = env, name = vim.fs.basename(env), source = "picked", root = root, manager = manager }
  end

  local last = project.boundary(path)
  local dir = project.dir(path)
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
    local exe, env = env_python(project.shell[var] or "")
    if exe and env then
      return { exe = exe, env = env, name = vim.fs.basename(env), source = "shell", root = root, manager = manager }
    end
  end

  local fallback = { exe = project.tool("python3", project.dir(path)), name = "system", source = "system", root = root,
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
function M.find_async(path, fn)
  local python = M.find(path)
  local entry = python.pending and asked[python.root]
  if not entry or not entry.waiting then return fn(python) end
  table.insert(entry.waiting, function() fn(M.find(path)) end)
end

--- The uv workspace around the project, or the project.
---@param path string
---@return string?
function M.top(path)
  local root = M.root(path)
  return root and (project.workspace(root, "pyproject.toml", "[tool.uv.workspace]"))
end

--- Whether the project at `root` is itself installed in the environment, so
--- that its modules are found from anywhere.
---@param python noethervim.Python
---@param root string?
---@return boolean
local function installed(python, root)
  local name = root and project.toml_name(root, "pyproject.toml", "[project]")
  if not name or not python.env then return false end
  name = name:lower():gsub("[-_.]+", "_")
  return #vim.fn.glob(vim.fn.escape(python.env, "[]*?") .. "/lib/python3*/site-packages/" .. name .. "-*.dist-info", true, true) > 0
end

--- The Django project around `path`: where its manage.py is, and the settings
--- that names.
---@param path string
---@return string? dir, string? settings
function M.django(path)
  local dir = project.up(path, { "manage.py" })
  local text = dir and project.read(dir .. "/manage.py") or ""
  if not text:find("DJANGO_SETTINGS_MODULE", 1, true) then return nil end
  return dir, text:match("DJANGO_SETTINGS_MODULE[\"'],%s*[\"']([%w_.]+)")
end

--- Whether `path` is named as tests are. Django's are in each app's tests.py.
---@param path string
---@return boolean
function M.is_test_file(path)
  local name = vim.fs.basename(path)
  return name:find("^test_.*%.py$") ~= nil or name:find("_test%.py$") ~= nil
    or name == "tests.py" and M.django(path) ~= nil
end

--- Said when the project's own tool has not made its environment: the run
--- goes ahead, and a missing import would otherwise be the first sign.
M.MAKE = { poetry = "poetry install", pipenv = "pipenv install", pdm = "pdm install", pixi = "pixi install" }

--- The module `path` is, and the directory to start it from.
---@param path string
---@return string module, string dir
function M.module_of(path)
  local dir, parts = vim.fs.dirname(path), {}
  local stem = vim.fs.basename(path):gsub("%.py$", "")
  if stem ~= "__main__" and stem ~= "__init__" then parts[1] = stem end
  repeat
    table.insert(parts, 1, vim.fs.basename(dir))
    dir = vim.fs.dirname(dir)
  until not project.exists(dir, "__init__.py")
  return table.concat(parts, "."), dir
end

--- The environment is there and its Python is not: it was removed or
--- upgraded after the environment was made.
---@param python noethervim.Python
---@return { error: string }?
function M.broken(python)
  if not python.env or vim.fn.executable(python.exe) == 1 then return nil end
  return { error = ("The Python of %s no longer exists. Delete that directory, then make it again: `%s`")
    :format(vim.fn.fnamemodify(python.env, ":~:."), python.manager == "uv" and "uv sync"
      or M.MAKE[python.manager] or "python3 -m venv .venv") }
end

---@class noethervim.PythonLaunch
---@field python noethervim.Python
---@field module? string  what `-m` is given, when it is started as a module
---@field cwd string
---@field error? string

--- How the file is started, for running it and for debugging it.
---@param ctx noethervim.RunContext
---@return noethervim.PythonLaunch how
function M.launch(ctx)
  local python = ctx.await(function(done) M.find_async(ctx.path, done) end)
  local how = { python = python, cwd = ctx.dir, error = (M.broken(python) or {}).error }
  -- `from .x import y` works only in a module started by its name. Any
  -- other file runs as itself: `-m` would move its working directory and
  -- hide the files beside it from `import`.
  local packaged = project.exists(ctx.dir, "__init__.py") ~= nil
  if packaged and installed(python, ctx.root) then
    how.module, how.cwd = M.module_of(ctx.path), M.top(ctx.path) --[[@as string]]
  elseif ("\n" .. ctx.text()):find("\n%s*from%s+%.") then
    how.module, how.cwd = M.module_of(ctx.path)
  end
  return how
end

--- Whether `module` is installed in the environment; nil when that cannot
--- be seen from its files.
---@param python noethervim.Python
---@param module string
---@return boolean?
function M.has(python, module)
  if not python.env then return nil end
  for _, lib in ipairs({ "/lib/python3*/site-packages/", "/Lib/site-packages/" }) do
    if #vim.fn.glob(vim.fn.escape(python.env, "[]*?") .. lib .. module, true, true) > 0 then return true end
  end
  return false
end

local ADD = { uv = "uv add --dev %s", poetry = "poetry add --group dev %s", pdm = "pdm add -dG dev %s",
  pipenv = "pipenv install --dev %s", pixi = "pixi add %s" }

--- The command that adds a development tool to the project.
---@param python noethervim.Python
---@param package string
---@return string
function M.add_command(python, package)
  if python.manager == "conda" and python.env then
    return ("conda install -n %s %s"):format(vim.fs.basename(python.env), package)
  end
  if python.manager and ADD[python.manager] then return ADD[python.manager]:format(package) end
  local exe, here = python.exe, python.root == vim.fs.normalize(vim.uv.cwd() or "")
  -- Short where it can be: from the project, and without a shell's characters.
  exe = here and vim.fs.relpath(python.root, exe) or exe
  if not exe:find("^[%w_./+-]+$") then exe = vim.fn.shellescape(exe) else exe = vim.fn.fnamemodify(exe, ":~") end
  return ("%s -m pip install %s"):format(exe, package)
end

--- The names in `[project.scripts]` (or poetry's table) of a pyproject.toml.
---@return string[] names, table<string, string> modules  the module each is in
function M.scripts(root)
  local names, modules, inside = {}, {}, false
  for line in ((project.read(root .. "/pyproject.toml") or "") .. "\n"):gmatch("(.-)\r?\n") do
    local header = line:match("^%s*%[([^%[%]]+)%]")
    if header then
      inside = header == "project.scripts" or header == "tool.poetry.scripts"
    elseif inside then
      local name, module = line:match('^%s*"?([%w_.-]+)"?%s*=%s*["\']?([%w_.]*)')
      if name then
        names[#names + 1], modules[name] = name, module
      end
    end
  end
  return names, modules
end

--- The script that `module` is the program of: `shop = "shop.cli:main"`. Such
--- a file only defines main(), and running it alone would print nothing.
---@param ctx noethervim.RunContext
---@param how noethervim.PythonLaunch
---@return string? program  in the environment
function M.script_of(ctx, how)
  local root = ctx.root
  if not (root and how.module and how.python.env) or ctx.text():find("__main__", 1, true) then return nil end
  local names, modules = M.scripts(root)
  for _, name in ipairs(names) do
    if modules[name] == how.module then return project.exists(how.python.env, "bin", name) end
  end
end

return M
