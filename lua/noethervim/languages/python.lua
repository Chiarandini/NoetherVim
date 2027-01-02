--- Python: run with the project's interpreter, whatever manages it.

local project = require("noethervim.project")
local py = require("noethervim.languages.python.project")
local esc = vim.fn.shellescape

---@type noethervim.LanguageFile
local M = { name = "Python", root = py.PYTHON, top = py.top }

M.repl = { python = "Python" }

M.errors = [[%*\sFile "%f"\, line %l%.%#]]
M.error_last = true
M.error_says = "\n([^\n]*%S[^\n]*)%s*$"

M.install = { text = "Python", exe = "python3", link = "https://www.python.org/downloads/" }

--- A file of tests that does not run them itself.
local function is_test(ctx)
  return py.is_test_file(ctx.path) and not ctx.text():find("__main__", 1, true)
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
  if says(ctx.text()) or py.django(ctx.path) then return true end
  local root, looked = ctx.root, 0
  local function enter(dir) return not dir:find("^%.") and dir ~= "node_modules" and dir ~= "venv" and dir ~= "site-packages" end
  for name, kind in root and vim.fs.dir(root, { depth = 5, skip = function(dir) return enter(vim.fs.basename(dir)) end }) or function() end do
    if kind == "file" and py.is_test_file(root .. "/" .. name) then
      if says(project.read(root .. "/" .. name) or "") then return true end
      looked = looked + 1
      if looked == 50 then break end
    end
  end
  return false
end

--- Whether the project at `root` names packages, which its tests may import.
---@param root string
---@return boolean
local function has_packages(root)
  local toml = "\n" .. (project.read(root .. "/pyproject.toml") or "")
  return toml:find("\n%s*dependencies%s*=%s*%[%s*[\"']") ~= nil or toml:find("\n%s*%[dependency%-groups%]") ~= nil
    or toml:find("\n%s*%[tool%.[%w_.-]*dependencies[%w_.-]*%]") ~= nil
    or not toml:find("\n%s*%[project%]")
end

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

local function uv() return vim.fn.executable("uv") == 1 end

--- Whether to go through `uv run`: a uv project whose environment does not
--- exist yet. It makes the environment, as it would in a terminal.
local function through_uv(python)
  return python.manager == "uv" and python.missing and uv()
end

--- The command that makes the environment of the project at `root`, with what
--- the project says it needs.
---@param python noethervim.Python
---@param root string
---@return string cmd, boolean listed  whether the project lists packages
local function make_environment(python, root)
  if python.manager == "conda" then
    local _, file = py.conda_name(root)
    return "conda env create -f " .. (file or "environment.yml"), true
  end
  if python.manager == "uv" then return "uv sync", true end
  if py.MAKE[python.manager] then return py.MAKE[python.manager], true end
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
  local cmd = py.MAKE[python.manager]
  if python.manager == "pip" or python.manager == "conda" then
    local make, listed = make_environment(python, python.root)
    if not listed then return nil end
    cmd = make
  end
  return cmd and ("Running with the system's Python: this project has no environment yet (`%s`)."):format(cmd)
    or ("NoetherVim cannot tell where %s keeps this project's environment: :VenvSelect picks it."):format(python.manager)
end

function M.file(ctx)
  if ("\n" .. ctx.text()):find("\n# /// script%s*\n") then
    if vim.fn.executable("uv") ~= 1 then
      return { error = "This script lists its own dependencies, which needs uv: https://docs.astral.sh/uv/getting-started/installation/" }
    end
    return { cmd = "uv run --script " .. esc(ctx.path) .. args(ctx, ctx.itself), takes = ctx.itself }
  end
  local how = py.launch(ctx)
  if how.error then return { error = how.error } end
  if is_test(ctx) then
    local python, django = esc(how.python.exe), py.django(ctx.path)
    if py.has(how.python, "pytest") then
      return { cmd = python .. " -m pytest " .. esc(ctx.path), cwd = py.top(ctx.path) or ctx.dir, takes = false }
    end
    if django then
      local module = vim.fs.relpath(django, ctx.path):gsub("%.py$", ""):gsub("/", ".")
      return { cmd = ("%s manage.py test %s"):format(python, module), cwd = django, takes = false }
    end
    if needs_no_pytest(ctx) then
      local top = ctx.root or ctx.dir
      return { cmd = ("%s -m unittest %s"):format(python, esc(vim.fs.relpath(top, ctx.path) --[[@as string]])), cwd = top, takes = false }
    end
  end
  local script = py.script_of(ctx, how)
  if script then
    local name = vim.fs.basename(script)
    return { cmd = esc(script) .. args(ctx, name), cwd = how.cwd, takes = name }
  end
  local exe = through_uv(how.python) and "uv run python -u" or esc(how.python.exe) .. " -u"
  return { cmd = exe .. " " .. (how.module and "-m " .. how.module or esc(ctx.path)) .. args(ctx, ctx.itself), cwd = how.cwd,
    takes = ctx.itself, note = note(how.python) }
end

--- Whether `exe` can import `module`, asked of it: for a Python that is not
--- in an environment whose files could be looked at.
local function imports(exe, module)
  local ok, r = pcall(function() return vim.system({ exe, "-c", "import " .. module }, { text = true }):wait(5000) end)
  return ok and r.code == 0
end

--- What stops tests or the debugger before they start, with the way on.
---@param kind "test"|"debug"
---@param ctx noethervim.RunContext
---@return string? why, string? cmd, boolean? soon
function M.ready(kind, ctx)
  local python = py.find(ctx.path)
  local gone = py.broken(python)
  if gone then return gone.error end
  -- Tests that need nothing installed, in a project that names nothing.
  local bare = kind == "test" and python.missing and python.root and not has_packages(python.root) and needs_no_pytest(ctx)
  if python.manager == "uv" and python.missing and not bare then
    return "This project has no environment yet. Create it with `uv sync`.",
      "uv sync"
  end
  if not python.env and vim.fn.executable(python.exe) ~= 1 then
    return require("noethervim.language").absent("Python", M.install.link)
  end
  if kind == "test" and not bare and not python.env and python.root and python.missing and not imports(python.exe, "pytest") then
    local cmd, listed = make_environment(python, python.root)
    if listed then
      return "This project has no environment yet. Create it with `" .. cmd .. "`.", cmd
    end
  end
  if kind == "test" and not python.env and not needs_no_pytest(ctx) and not imports(python.exe, "pytest") then
    local cmd = uv() and (ctx.root and "uv add --dev pytest" or "uv init && uv add --dev pytest")
      or "python3 -m venv .venv && .venv/bin/python -m pip install pytest"
    return "Running tests needs a project with pytest: `" .. cmd .. "`", cmd
  end
  if kind == "test" and py.has(python, "pytest") == false and not needs_no_pytest(ctx) then
    local add = py.add_command(python, "pytest")
    return ("pytest is not installed in %s: `%s`"):format(vim.fn.fnamemodify(python.env, ":~:."), add), add
  end
  if kind == "debug" and vim.fn.executable("debugpy") ~= 1 and not imports("python3", "debugpy") then
    local absent, soon = require("noethervim.language.debugger").absent("Python", "debugpy")
    return absent, nil, soon
  end
end

function M.project(ctx)
  local root = ctx.root
  if not root then return { error = "No Python project here (looked for pyproject.toml, requirements.txt, .venv, ...)." } end
  local python = ctx.await(function(done) py.find_async(ctx.path, done) end)
  local gone = py.broken(python)
  if gone then return gone end
  local uv = through_uv(python)
  local exe = uv and "uv run python -u" or esc(python.exe) .. " -u"
  local items, scripts = {}, py.scripts(root)
  local top, workspace = project.workspace(root, "pyproject.toml", "[tool.uv.workspace]")
  -- A library of a workspace: what the others can run.
  if #scripts == 0 and workspace then
    for _, dir in ipairs(project.members(top, workspace:match("%[tool%.uv%.workspace%].*"), "pyproject.toml")) do
      vim.list_extend(scripts, (py.scripts(dir)))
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
  if #items == 1 then return items[1].plan end
  if #items > 1 then return { choose = { prompt = "Run which script?", items = items } } end

  local django = py.django(ctx.path)
  if django then
    return { cmd = exe .. " manage.py runserver" .. args(ctx, "runserver"), cwd = django, takes = "runserver", note = note(python),
      -- Without the reloader: it runs the server in a second process, which
      -- the debugger would not stop.
      debug = { program = django .. "/manage.py", args = { "runserver", "--noreload" } } }
  end
  for _, base in ipairs({ root .. "/src", root }) do
    local mains = vim.fn.glob(base .. "/*/__main__.py", true, true)
    if #mains == 1 then
      local name = vim.fs.basename(vim.fs.dirname(mains[1]))
      local takes = require("noethervim.run.arguments").itself(vim.fs.normalize(mains[1]), ctx.ft)
      return { cmd = exe .. " -m " .. name .. args(ctx, takes), cwd = base, takes = takes, note = note(python), debug = { module = name } }
    end
  end
  for _, name in ipairs({ "__main__.py", "main.py" }) do
    if project.exists(root, name) then
      local takes = require("noethervim.run.arguments").itself(root .. "/" .. name, ctx.ft)
      return { cmd = exe .. " " .. name .. args(ctx, takes), cwd = root, takes = takes, note = note(python), debug = { program = root .. "/" .. name } }
    end
  end
  return { error = "Nothing to run: no [project.scripts], __main__.py or main.py. "
    .. "`<Leader>rf` runs this file." }
end

function M.toolchain(path)
  local version = require("noethervim.language").version
  local python = version({ path and py.find(path).exe or "python3", "--version" })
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
function M.place(path, root)
  local python = py.find(path)
  local gone = py.broken(python)
  if gone then return { id = "environment", state = "missing", text = gone.error } end
  root = root or python.root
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
  if py.is_test_file(ctx.path) or name == "conftest.py" or name == "manage.py" or name:find("^__") then return nil end
  -- A Django app has one file for them, which `startapp` makes.
  if py.django(ctx.path) and project.exists(ctx.dir, "apps.py") and not project.exists(ctx.dir, "tests") then
    return { path = ctx.dir .. "/tests.py", lines = { "from django.test import TestCase", "", "",
      "class ExampleTest(TestCase):", "    def test_example(self):", "        self.assertEqual(1 + 1, 2)" } }
  end
  local stem = name:gsub("%.py$", "")
  local root, dir = ctx.root, ctx.dir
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
  if needs_no_pytest(ctx) and not py.has(py.find(ctx.path), "pytest") then
    return { path = path, lines = { "import unittest", "", "", ("class %sTest(unittest.TestCase):"):format(stem:sub(1, 1):upper() .. stem:sub(2)),
      ("    def test_%s(self):"):format(fn:lower()), "        self.assertEqual(1 + 1, 2)" } }
  end
  local module = project.exists(ctx.dir, "__init__.py") and py.module_of(ctx.path) or stem
  return { path = path, lines = { ("from %s import %s"):format(module, fn), "", "",
    ("def test_%s():"):format(fn:lower()), ("    assert %s(...) == ..."):format(fn) } }
end

function M.code_file(ctx)
  local name = vim.fs.basename(ctx.path)
  if name == "tests.py" and py.is_test_file(ctx.path) then
    return project.exists(ctx.dir, "models.py") or project.exists(ctx.dir, "views.py") or false
  end
  local stem = name:match("^test_(.+)%.py$") or name:match("^(.+)_test%.py$")
  return stem and (project.find(ctx.root or ctx.dir, { stem .. ".py" }) or false)
end

function M.library(path)
  return { type = (py.add_command(py.find(path), ""):gsub(" %-%-dev", ""):gsub(" %-%-group dev", ""):gsub(" %-dG dev", "")) }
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
