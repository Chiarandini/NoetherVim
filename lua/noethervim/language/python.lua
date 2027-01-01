--- Python: run with the project's interpreter, whatever manages it.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.python: noethervim.Language
local M = { name = "Python", fts = { "python" } }

M.install = { text = "Python", link = "https://www.python.org/downloads/" }

function M.root(path) return (project.up(path, project.PYTHON)) end

local function args(ctx) return ctx.args ~= "" and " " .. ctx.args or "" end

--- The module `path` is, and the directory to start it from.
local function module_of(path)
  local dir, parts = vim.fs.dirname(path), {}
  local stem = vim.fs.basename(path):gsub("%.py$", "")
  if stem ~= "__main__" and stem ~= "__init__" then parts[1] = stem end
  repeat
    table.insert(parts, 1, vim.fs.basename(dir))
    dir = vim.fs.dirname(dir)
  until not project.exists(dir, "__init__.py")
  return table.concat(parts, "."), dir
end

--- Whether to go through `uv run`: a uv project whose environment does not
--- exist yet. It makes the environment, as it would in a terminal.
local function through_uv(python)
  return python.manager == "uv" and python.missing and vim.fn.executable("uv") == 1
end

--- Said when the project's own tool has not made its environment: the run
--- goes ahead, and a missing import would otherwise be the first sign.
local MAKE = { poetry = "poetry install", pipenv = "pipenv install", pdm = "pdm install", pixi = "pixi install" }
local function note(python)
  if not python.missing or python.manager == "uv" or python.manager == "pip" then return nil end
  local cmd = MAKE[python.manager]
  return cmd and ("No environment for this project yet, so this is the system's Python: %s"):format(cmd)
    or ("NoetherVim cannot tell where %s keeps this project's environment: :VenvSelect picks it."):format(python.manager)
end

--- The environment is there and its Python is not: it was removed or
--- upgraded after the environment was made.
local function broken(python)
  if not python.env or vim.fn.executable(python.exe) == 1 then return nil end
  return { error = ("The Python of %s is gone (removed or upgraded since). Delete that directory and make it again: %s")
    :format(vim.fn.fnamemodify(python.env, ":~:."), python.manager == "uv" and "uv sync"
      or MAKE[python.manager] or "python3 -m venv .venv") }
end

function M.file(ctx, done)
  local text = ctx.text()
  if ("\n" .. text):find("\n# /// script%s*\n") then
    if vim.fn.executable("uv") ~= 1 then
      return done({ error = "This script lists its own dependencies (# /// script), which uv installs and runs, and uv "
        .. "is not installed: https://docs.astral.sh/uv/getting-started/installation/" })
    end
    return done({ cmd = "uv run --script " .. esc(ctx.path) .. args(ctx) })
  end
  M.launch(ctx, function(how)
    if how.error then return done({ error = how.error }) end
    local exe = through_uv(how.python) and "uv run python -u" or esc(how.python.exe) .. " -u"
    done({ cmd = exe .. " " .. (how.module and "-m " .. how.module or esc(ctx.path)) .. args(ctx), cwd = how.cwd,
      note = note(how.python) })
  end)
end

--- How the file is started, for running it and for debugging it.
---@param ctx noethervim.RunContext
---@param done fun(how: { python: noethervim.Python, module?: string, cwd: string, error?: string })
function M.launch(ctx, done)
  project.python_async(ctx.path, function(python)
    local how = { python = python, cwd = ctx.dir, error = (broken(python) or {}).error }
    -- `from .x import y` works only in a module started by its name. Any
    -- other file runs as itself: `-m` would move its working directory and
    -- hide the files beside it from `import`.
    if ("\n" .. ctx.text()):find("\n%s*from%s+%.") then how.module, how.cwd = module_of(ctx.path) end
    done(how)
  end)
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
  if python.manager and ADD[python.manager] then return ADD[python.manager]:format(package) end
  return ("%s -m pip install %s"):format(vim.fn.fnamemodify(python.exe, ":~:."), package)
end

--- What stops tests or the debugger before they start, with the way on.
---@param kind "test"|"debug"
---@param ctx noethervim.RunContext
---@return string?
function M.ready(kind, ctx)
  local python = project.python(ctx.path)
  local gone = broken(python)
  if gone then return gone.error end
  if python.manager == "uv" and python.missing then
    return "This uv project has no environment yet. `uv sync` in a terminal makes it, with everything the project needs."
  end
  if kind == "test" and M.has(python, "pytest") == false and not ctx.text():find("unittest", 1, true) then
    return ("pytest is not installed in %s: %s"):format(vim.fn.fnamemodify(python.env, ":~:."),
      M.add_command(python, "pytest"))
  end
end

--- The names in `[project.scripts]` (or poetry's table) of a pyproject.toml.
---@return string[]
function M.scripts(root)
  local names, inside = {}, false
  for line in ((project.read(root .. "/pyproject.toml") or "") .. "\n"):gmatch("(.-)\r?\n") do
    local header = line:match("^%s*%[([^%[%]]+)%]")
    if header then
      inside = header == "project.scripts" or header == "tool.poetry.scripts"
    elseif inside then
      names[#names + 1] = line:match('^%s*"?([%w_.-]+)"?%s*=')
    end
  end
  return names
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Python project here (looked for pyproject.toml, requirements.txt, .venv, ...)." }) end
  project.python_async(ctx.path, function(python)
    local gone = broken(python)
    if gone then return done(gone) end
    local uv = through_uv(python)
    local exe = uv and "uv run python -u" or esc(python.exe) .. " -u"
    local items = {}
    for _, name in ipairs(M.scripts(root)) do
      local bin = python.env and project.exists(python.env, "bin", name)
      local cmd = bin and esc(bin) or (python.manager == "uv" and vim.fn.executable("uv") == 1) and "uv run " .. name
        or python.manager == "poetry" and "poetry run " .. name
      items[#items + 1] = { label = name, plan = cmd and { cmd = cmd .. args(ctx), cwd = root } or {
        error = ("`%s` is a script of this project, and the project is not installed in its environment: "
          .. "%s -m pip install -e ."):format(name, vim.fn.fnamemodify(python.exe, ":~:.")) } }
    end
    if #items == 1 then return done(items[1].plan) end
    if #items > 1 then return done({ choose = { prompt = "Run which script?", items = items } }) end

    for _, base in ipairs({ root .. "/src", root }) do
      local mains = vim.fn.glob(base .. "/*/__main__.py", true, true)
      if #mains == 1 then
        return done({ cmd = exe .. " -m " .. vim.fs.basename(vim.fs.dirname(mains[1])) .. args(ctx), cwd = base, note = note(python) })
      end
    end
    for _, name in ipairs({ "__main__.py", "main.py" }) do
      if project.exists(root, name) then return done({ cmd = exe .. " " .. name .. args(ctx), cwd = root, note = note(python) }) end
    end
    done({ error = "This project does not say what running it means: no [project.scripts], no __main__.py and no "
      .. "main.py. <Leader>rf runs the file you are in." })
  end)
end

return M
