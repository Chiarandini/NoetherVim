--- Files and directories: where a project begins, what is in its files, which
--- tool a version manager gives for a directory. It knows no language: those
--- ask here, and what they know of themselves is in noethervim.language.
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

--- Where a search upward for something the project owns has to stop: the
--- repository's root, or below the home directory.
---@param path string
---@return fun(dir: string): boolean last
function M.boundary(path)
  local repo = vim.fs.root(M.dir(path), ".git")
  local home = vim.fs.normalize(uv.os_homedir() or "/")
  return function(dir)
    return dir == repo or dir == home or vim.fs.dirname(dir) == home or vim.fs.dirname(dir) == dir
  end
end

--- The directories at or above `path` holding one of `markers`, the nearest
--- first, as far as what is above can belong to the same project.
---@param path string
---@param markers string[]
---@return fun(): string? dir, string? marker
function M.climb(path, markers)
  local last = M.boundary(path)
  local dir = M.dir(path) ---@type string?
  return function()
    while dir do
      local at = dir ---@type string
      dir = not last(at) and vim.fs.dirname(at) or nil
      for _, name in ipairs(markers) do
        if M.exists(at, name) then return at, name end ---@diagnostic disable-line: redundant-return-value
      end
    end
  end
end

--- The nearest directory at or above `path` holding one of `markers`, in the
--- same repository: a package.json in your home directory is not what every
--- project below it belongs to.
---@param path string
---@param markers string[]
---@return string? dir, string? marker
function M.up(path, markers) return M.climb(path, markers)() end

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
    return not SKIP[name] and name:sub(1, 1) ~= "."
  end }) do
    if kind == "file" and wanted[vim.fs.basename(path)] then return vim.fs.normalize(dir .. "/" .. path) end
  end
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

return M
