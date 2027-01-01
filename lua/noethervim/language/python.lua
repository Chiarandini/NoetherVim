--- Python: run with the project's interpreter, whatever manages it.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.python: noethervim.Language
local M = { name = "Python", fts = { "python" } }

M.repl = { python = "Python" }

M.errors = [[%*\sFile "%f"\, line %l%.%#]]
M.error_last = true
M.error_says = "\n([^\n]*%S[^\n]*)%s*$"

M.install = { text = "Python", exe = "python3", link = "https://www.python.org/downloads/" }

function M.root(path) return (project.up(path, project.PYTHON)) end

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

--- A file of tests that does not run them itself.
local function is_test(ctx)
  return M.is_test_file(ctx.path) and not ctx.text():find("__main__", 1, true)
end

local UNITTEST = { "\n%s*import%s+unittest", "\n%s*from%s+unittest" }

--- Whether the tests are written for Python's own unittest, or Django's,
--- which is built on it: those need nothing installed.
---@param ctx noethervim.RunContext
---@return boolean
local function needs_no_pytest(ctx)
  local function says(text)
    return vim.iter(UNITTEST):any(function(line) return ("\n" .. text):find(line) ~= nil end)
  end
  if says(ctx.text()) or M.django(ctx.path) then return true end
  local root, looked = M.root(ctx.path), 0
  local function enter(dir) return not dir:find("^%.") and dir ~= "node_modules" and dir ~= "venv" and dir ~= "site-packages" end
  for name, kind in root and vim.fs.dir(root, { depth = 5, skip = function(dir) return enter(vim.fs.basename(dir)) end }) or function() end do
    if kind == "file" and M.is_test_file(root .. "/" .. name) then
      if says(project.read(root .. "/" .. name) or "") then return true end
      looked = looked + 1
      if looked == 50 then break end
    end
  end
  return false
end

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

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

local function uv() return vim.fn.executable("uv") == 1 end

--- Whether to go through `uv run`: a uv project whose environment does not
--- exist yet. It makes the environment, as it would in a terminal.
local function through_uv(python)
  return python.manager == "uv" and python.missing and uv()
end

--- Said when the project's own tool has not made its environment: the run
--- goes ahead, and a missing import would otherwise be the first sign.
local MAKE = { poetry = "poetry install", pipenv = "pipenv install", pdm = "pdm install", pixi = "pixi install" }

--- The command that makes the environment of the project at `root`, with what
--- the project says it needs.
---@param python noethervim.Python
---@param root string
---@return string cmd, boolean listed  whether the project lists packages
local function make_environment(python, root)
  if python.manager == "conda" then
    local _, file = project.conda_name(root)
    return "conda env create -f " .. (file or "environment.yml"), true
  end
  if python.manager == "uv" then return "uv sync", true end
  if MAKE[python.manager] then return MAKE[python.manager], true end
  if project.exists(root, "requirements.txt") then
    return uv() and "uv venv && uv pip install -r requirements.txt"
      or "python3 -m venv .venv && .venv/bin/python -m pip install -r requirements.txt", true
  end
  if ("\n" .. (project.read(root .. "/pyproject.toml") or "")):find("\n%[project%]") then
    return uv() and "uv sync" or "python3 -m venv .venv && .venv/bin/python -m pip install -e .", true
  end
  return uv() and "uv venv" or "python3 -m venv .venv", false
end

local function note(python)
  if not python.missing or python.manager == "uv" then return nil end
  local cmd = MAKE[python.manager]
  if python.manager == "pip" or python.manager == "conda" then
    local make, listed = make_environment(python, python.root)
    if not listed then return nil end
    cmd = make
  end
  return cmd and ("Running with the system's Python: this project has no environment yet (`%s`)."):format(cmd)
    or ("NoetherVim cannot tell where %s keeps this project's environment: :VenvSelect picks it."):format(python.manager)
end

--- The environment is there and its Python is not: it was removed or
--- upgraded after the environment was made.
local function broken(python)
  if not python.env or vim.fn.executable(python.exe) == 1 then return nil end
  return { error = ("The Python of %s no longer exists. Delete that directory, then make it again: `%s`")
    :format(vim.fn.fnamemodify(python.env, ":~:."), python.manager == "uv" and "uv sync"
      or MAKE[python.manager] or "python3 -m venv .venv") }
end

function M.file(ctx, done)
  local text = ctx.text()
  if ("\n" .. text):find("\n# /// script%s*\n") then
    if vim.fn.executable("uv") ~= 1 then
      return done({ error = "This script lists its own dependencies, which needs uv: https://docs.astral.sh/uv/getting-started/installation/" })
    end
    return done({ cmd = "uv run --script " .. esc(ctx.path) .. args(ctx, ctx.itself), takes = ctx.itself })
  end
  M.launch(ctx, function(how)
    if how.error then return done({ error = how.error }) end
    if is_test(ctx) then
      local python, django = esc(how.python.exe), M.django(ctx.path)
      if M.has(how.python, "pytest") then
        return done({ cmd = python .. " -m pytest " .. esc(ctx.path), cwd = M.top(ctx.path) or ctx.dir })
      end
      if django then
        local module = vim.fs.relpath(django, ctx.path):gsub("%.py$", ""):gsub("/", ".")
        return done({ cmd = ("%s manage.py test %s"):format(python, module), cwd = django })
      end
      if needs_no_pytest(ctx) then
        local top = M.root(ctx.path) or ctx.dir
        return done({ cmd = ("%s -m unittest %s"):format(python, esc(vim.fs.relpath(top, ctx.path))), cwd = top })
      end
    end
    local script = M.script_of(ctx, how)
    if script then
      local name = vim.fs.basename(script)
      return done({ cmd = esc(script) .. args(ctx, name), cwd = how.cwd, takes = name })
    end
    local exe = through_uv(how.python) and "uv run python -u" or esc(how.python.exe) .. " -u"
    done({ cmd = exe .. " " .. (how.module and "-m " .. how.module or esc(ctx.path)) .. args(ctx, ctx.itself), cwd = how.cwd,
      takes = ctx.itself,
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
    local root, packaged = M.root(ctx.path), project.exists(ctx.dir, "__init__.py") ~= nil
    if packaged and installed(python, root) then
      how.module, how.cwd = module_of(ctx.path), M.top(ctx.path) --[[@as string]]
    elseif ("\n" .. ctx.text()):find("\n%s*from%s+%.") then
      how.module, how.cwd = module_of(ctx.path)
    end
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

--- Whether `exe` can import `module`, asked of it: for a Python that is not
--- in an environment whose files could be looked at.
local function imports(exe, module)
  local ok, r = pcall(function() return vim.system({ exe, "-c", "import " .. module }, { text = true }):wait(5000) end)
  return ok and r.code == 0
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
  return ("%s -m pip install %s"):format(vim.fn.fnamemodify(python.exe, ":~:."), package)
end

--- What stops tests or the debugger before they start, with the way on.
---@param kind "test"|"debug"
---@param ctx noethervim.RunContext
---@return string? why, string? cmd, boolean? soon
function M.ready(kind, ctx)
  local python = project.python(ctx.path)
  local gone = broken(python)
  if gone then return gone.error end
  if python.manager == "uv" and python.missing then
    return "This project has no environment yet. Create it with `uv sync`.",
      "uv sync"
  end
  if kind == "test" and not python.env and python.root and python.missing and not imports(python.exe, "pytest") then
    local cmd, listed = make_environment(python, python.root)
    if listed then
      return "This project has no environment yet. Create it with `" .. cmd .. "`.", cmd
    end
  end
  if kind == "test" and not python.env and not needs_no_pytest(ctx) and not imports(python.exe, "pytest") then
    local cmd = uv() and (M.root(ctx.path) and "uv add --dev pytest" or "uv init && uv add --dev pytest")
      or "python3 -m venv .venv && .venv/bin/python -m pip install pytest"
    return "Running tests needs a project with pytest: `" .. cmd .. "`", cmd
  end
  if kind == "test" and M.has(python, "pytest") == false and not needs_no_pytest(ctx) then
    local add = M.add_command(python, "pytest")
    return ("pytest is not installed in %s: `%s`"):format(vim.fn.fnamemodify(python.env, ":~:."), add), add
  end
  if kind == "debug" and vim.fn.executable("debugpy") ~= 1 and not imports("python3", "debugpy") then
    local absent, soon = require("noethervim.language.debugger").absent("Python", "debugpy")
    return absent, nil, soon
  end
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
---@param how { python: noethervim.Python, module?: string }
---@return string? program  in the environment
function M.script_of(ctx, how)
  local root = M.root(ctx.path)
  if not (root and how.module and how.python.env) or ctx.text():find("__main__", 1, true) then return nil end
  local names, modules = M.scripts(root)
  for _, name in ipairs(names) do
    if modules[name] == how.module then return project.exists(how.python.env, "bin", name) end
  end
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Python project here (looked for pyproject.toml, requirements.txt, .venv, ...)." }) end
  project.python_async(ctx.path, function(python)
    local gone = broken(python)
    if gone then return done(gone) end
    local uv = through_uv(python)
    local exe = uv and "uv run python -u" or esc(python.exe) .. " -u"
    local items, scripts = {}, M.scripts(root)
    local top, workspace = project.workspace(root, "pyproject.toml", "[tool.uv.workspace]")
    -- A library of a workspace: what the others can run.
    if #scripts == 0 and workspace then
      for _, dir in ipairs(project.members(top, workspace:match("%[tool%.uv%.workspace%].*"), "pyproject.toml")) do
        vim.list_extend(scripts, (M.scripts(dir)))
      end
    end
    for _, name in ipairs(scripts) do
      local bin = python.env and project.exists(python.env, "bin", name)
      local cmd = bin and esc(bin) or (python.manager == "uv" and vim.fn.executable("uv") == 1) and "uv run " .. name
        or python.manager == "poetry" and "poetry run " .. name
      items[#items + 1] = { label = name, plan = cmd and { cmd = cmd .. args(ctx, name), cwd = top, takes = name, debug = bin and { program = bin } } or {
        error = ("To run `%s`, install the project into its environment: "
          .. "`%s -m pip install -e .`"):format(name, vim.fn.fnamemodify(python.exe, ":~:.")) } }
    end
    if #items == 1 then return done(items[1].plan) end
    if #items > 1 then return done({ choose = { prompt = "Run which script?", items = items } }) end

    local django = M.django(ctx.path)
    if django then
      return done({ cmd = exe .. " manage.py runserver" .. args(ctx, "runserver"), cwd = django, takes = "runserver", note = note(python),
        -- Without the reloader: it runs the server in a second process, which
        -- the debugger would not stop.
        debug = { program = django .. "/manage.py", args = { "runserver", "--noreload" } } })
    end
    for _, base in ipairs({ root .. "/src", root }) do
      local mains = vim.fn.glob(base .. "/*/__main__.py", true, true)
      if #mains == 1 then
        local name = vim.fs.basename(vim.fs.dirname(mains[1]))
        local takes = require("noethervim.run").itself(vim.fs.normalize(mains[1]), ctx.ft)
        return done({ cmd = exe .. " -m " .. name .. args(ctx, takes), cwd = base, takes = takes, note = note(python), debug = { module = name } })
      end
    end
    for _, name in ipairs({ "__main__.py", "main.py" }) do
      if project.exists(root, name) then
        local takes = require("noethervim.run").itself(root .. "/" .. name, ctx.ft)
        return done({ cmd = exe .. " " .. name .. args(ctx, takes), cwd = root, takes = takes, note = note(python), debug = { program = root .. "/" .. name } })
      end
    end
    done({ error = "Nothing to run: no [project.scripts], __main__.py or main.py. "
      .. "`<Leader>rf` runs this file." })
  end)
end

function M.toolchain(path)
  local version = require("noethervim.language").version
  local python = version({ path and project.python(path).exe or "python3", "--version" })
  local has_uv = uv() and version({ "uv", "--version" }) or nil
  if not python and not has_uv then
    return { id = "toolchain", state = "missing", text = require("noethervim.language").absent("Python"), absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = table.concat({ python or "no python3 (uv fetches one)",
    has_uv and has_uv:match("^uv [%d.]+") or nil }, ", ") }
end

--- What the project is called, and the workspace it is in.
---@param root string?
---@return string?
local function called(root)
  if not root then return nil end
  local function name(dir) return project.toml_name(dir, "pyproject.toml", "[project]") or vim.fs.basename(dir) end
  local top = project.workspace(root, "pyproject.toml", "[tool.uv.workspace]")
  return project.described(name(root), top ~= root and name(top) or nil)
end

--- How the project is set up, in the words of the tool that manages it.
function M.place(path)
  local python = project.python(path)
  local gone = broken(python)
  if gone then return { id = "environment", state = "missing", text = gone.error } end
  local root = python.root or M.root(path)
  local whole = called(root)
  local managed = python.manager and python.manager ~= "pip" and (python.manager .. " project") or nil
  if python.env and not python.missing then
    return { id = "environment", state = "ok", text = python.name .. (managed and (" (" .. managed .. ")") or ""),
      cwd = root, project = whole }
  end
  if python.pending then
    return { id = "environment", state = "waiting", text = ("asking %s where its environment is"):format(python.manager), project = whole }
  end
  if root then
    return { id = "environment", state = "missing", text = "no environment yet", cmd = (make_environment(python, root)), cwd = root, project = whole }
  end
  return { id = "environment", state = "note", outside = true, text = "no project: this file uses the system's Python, without packages", cmd = M.start().here, cwd = vim.fs.dirname(path) }
end

--- Beside the file, where pytest's own way of importing finds the module; in
--- `tests/` where the project has that, or keeps its code in `src/`.
function M.test_file(ctx)
  local name = vim.fs.basename(ctx.path)
  if M.is_test_file(ctx.path) or name == "conftest.py" or name == "manage.py" or name:find("^__") then return nil end
  -- A Django app has one file for them, which `startapp` makes.
  if M.django(ctx.path) and project.exists(ctx.dir, "apps.py") and not project.exists(ctx.dir, "tests") then
    return { path = ctx.dir .. "/tests.py", lines = { "from django.test import TestCase", "", "",
      "class ExampleTest(TestCase):", "    def test_example(self):", "        self.assertEqual(1 + 1, 2)" } }
  end
  local stem = name:gsub("%.py$", "")
  local root, dir = M.root(ctx.path), ctx.dir
  if root and (project.exists(root, "tests") or vim.startswith(ctx.path, root .. "/src/")) then dir = root .. "/tests" end
  -- Kept in a directory of their kind: tests/unit/.
  local there = vim.fs.find({ "test_" .. stem .. ".py", stem .. "_test.py" }, { path = dir, type = "file" })[1]
  if there then return { path = vim.fs.normalize(there), lines = {} } end
  local path = dir .. "/test_" .. stem .. ".py"
  local text = "\n" .. ctx.text()
  local fn = text:match("\ndef ([%a][%w_]*)%(") or text:match("\nclass ([%a][%w_]*)")
  if fn == "main" or not fn then
    return { path = path, lines = { "def test_" .. stem .. "():", "    assert 1 + 1 == 2" } }
  end
  if needs_no_pytest(ctx) and not M.has(project.python(ctx.path), "pytest") then
    return { path = path, lines = { "import unittest", "", "", ("class %sTest(unittest.TestCase):"):format(stem:sub(1, 1):upper() .. stem:sub(2)),
      ("    def test_%s(self):"):format(fn:lower()), "        self.assertEqual(1 + 1, 2)" } }
  end
  local module = project.exists(ctx.dir, "__init__.py") and module_of(ctx.path) or stem
  return { path = path, lines = { ("from %s import %s"):format(module, fn), "", "",
    ("def test_%s():"):format(fn:lower()), ("    assert %s(...) == ..."):format(fn) } }
end

function M.code_file(ctx)
  local name = vim.fs.basename(ctx.path)
  if name == "tests.py" and M.is_test_file(ctx.path) then
    return project.exists(ctx.dir, "models.py") or project.exists(ctx.dir, "views.py") or false
  end
  local stem = name:match("^test_(.+)%.py$") or name:match("^(.+)_test%.py$")
  return stem and (project.find(M.root(ctx.path) or ctx.dir, { stem .. ".py" }) or false)
end

function M.library(path)
  return { type = (M.add_command(project.python(path), ""):gsub(" %-%-dev", ""):gsub(" %-%-group dev", ""):gsub(" %-dG dev", "")) }
end

function M.start()
  if uv() then
    return { here = "uv init", new = "uv init hello && cd hello", open = "main.py",
      link = "https://docs.astral.sh/uv/guides/projects/" }
  end
  return { here = "python3 -m venv .venv", new = "mkdir hello && cd hello && python3 -m venv .venv", open = "main.py",
    link = "https://docs.python.org/3/library/venv.html" }
end

M.commands = { { ":VenvSelect", "use another environment" } }

M.learn = { { "The Python tutorial", "https://docs.python.org/3/tutorial/" },
  { "Projects and packages with uv", "https://docs.astral.sh/uv/guides/projects/" },
  { "Testing with pytest", "https://docs.pytest.org/en/stable/getting-started.html" } }

return M
