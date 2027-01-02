--- C and C++: a project of CMake, Meson or Make, or one file on its own.

local project = require("noethervim.project")
local cc = require("noethervim.languages.c.project")
local esc = vim.fn.shellescape

---@type noethervim.LanguageFile
local M = { name = "C/C++", root = cc.root, debugger = "codelldb" }

-- The last two are what assert() prints, on macOS and on Linux.
M.errors = [[%f:%l:%c: %trror: %m,%f:%l:%c: fatal %trror: %m,%EAssertion failed: %m\, function %.%#\, file %f\, line %l.,%E%.%#: %f:%l: %.%#: Assertion %m]]

M.install = vim.fn.has("mac") == 1 and { text = "Apple's compilers: xcode-select --install",
  cmd = "xcode-select --install", link = "https://developer.apple.com/xcode/resources/" }
  or { text = "GCC, usually your package manager's `gcc` and `g++`, or Clang", link = "https://gcc.gnu.org/install/binaries.html" }

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

function M.project(ctx)
  local system = cc.system(ctx.path)
  if system then return system.project(ctx) end
  return { error = "No C or C++ project here (looked for CMakeLists.txt, meson.build and a Makefile)." }
end

function M.tests(ctx)
  local system = cc.system(ctx.path)
  return system and system.tests(ctx)
end

function M.ready(kind, ctx)
  if kind ~= "test" then return nil end
  local system = cc.system(ctx.path)
  if system == cc.make then
    if cc.make.tests(ctx) then return nil end
  elseif system then
    return vim.fn.executable(system.exe) ~= 1 and system.MISSING or nil
  end
  return ("C and C++ tests need a CMake project%s. `:help noethervim-cmake` has an example to copy.")
    :format(system and ", or a `test:` target in the Makefile" or "")
end

function M.file(ctx)
  if cc.system(ctx.path) then return nil end
  if ctx.path:find("%.h[px]*$") then return { error = "A header is not a program. Run the file with `main()`." } end
  local compile, program, cwd, others = cc.compile(ctx.path, ctx.ft)
  return { cmd = compile .. " && " .. esc(program) .. args(ctx, ctx.itself), cwd = cwd,
    build = compile, program = program, takes = ctx.itself,
    note = #others > 0 and ("Compiled together with %s, whose header it includes. A program of several files usually "
      .. "has a CMakeLists.txt."):format(table.concat(vim.tbl_map(vim.fs.basename, others), ", ")) or nil }
end

function M.preview(ctx)
  local system = cc.system(ctx.path)
  if system == cc.make then return "builds with make, then starts the newest program" end
  return system and ("builds with %s, then starts the program this file is in"):format(system.name) or nil
end

function M.toolchain()
  local version = require("noethervim.language").version
  local compiler = version({ vim.env.CC or "cc", "--version" })
  if not compiler then
    return { id = "toolchain", state = "missing", text = "No C compiler was found. " .. M.install.text, absent = true,
      cmd = M.install.cmd, link = M.install.link }
  end
  local cmake = version({ "cmake", "--version" })
  return { id = "toolchain", state = "ok",
    text = compiler:gsub(" %(.*$", "") .. ", " .. (cmake and cmake:gsub(" version", "") or "no CMake") }
end

function M.place(path)
  local system, top = cc.system(path)
  if system and top and system.build_dir then
    if vim.fn.executable(system.exe) ~= 1 then
      return { id = "project", state = "missing", text = ("a %s project, but %s is not installed"):format(system.name, system.name),
        link = system.link, cwd = top }
    end
    local dir, ready = system.build_dir(top)
    return { id = "project", state = "ok", cwd = top, text = ("%s (%s), %s"):format(system.title(top), system.name,
      ready and "built in " .. (vim.fs.relpath(top, dir) or dir) or "set up when you first run it") }
  end
  local root = cc.root(path)
  if root then
    if project.exists(root, "compile_commands.json") or project.exists(root, "compile_flags.txt") then
      return { id = "project", state = "ok", text = "a project with its compile commands", cwd = root }
    end
    return { id = "project", state = "note", text = "a Makefile. If clangd underlines an #include, run Bear "
      .. "(https://github.com/rizsotto/Bear)", cmd = "bear -- make", cwd = root }
  end
  return { id = "project", state = "note", outside = true, text = "no project: this file is compiled by itself. Note: libraries and tests "
    .. "need a project", link = M.start().link }
end

local SOURCES = { ".c", ".cpp", ".cc", ".cxx" }

--- There is no one place for them, so what is there is found by its name.
---@param ctx noethervim.RunContext
function M.test_file(ctx)
  local stem = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  local names = {}
  for _, ext in ipairs(SOURCES) do
    vim.list_extend(names, { "test_" .. stem .. ext, stem .. "_test" .. ext, stem .. "_tests" .. ext, stem .. "Test" .. ext })
  end
  local path = project.find(ctx.root or ctx.dir, names)
  return path and { path = path } or nil
end

function M.code_file(ctx)
  local name = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  local stem = name:match("^test_(.+)$") or name:match("^(.+)_tests?$") or name:match("^(.+)Test$")
  if not stem then return nil end
  return project.find(ctx.root or ctx.dir, vim.tbl_map(function(ext) return stem .. ext end, SOURCES)) or false
end

function M.start()
  return { help = "noethervim-cmake", link = "https://cmake.org/cmake/help/latest/guide/tutorial/index.html" }
end

M.commands = { { ":LspClangdSwitchSourceHeader", "from the source to its header, and back" } }

M.learn = { { "Learn C++", "https://www.learncpp.com/" }, { "Beej's guide to C", "https://beej.us/guide/bgc/" },
  { "The CMake tutorial", "https://cmake.org/cmake/help/latest/guide/tutorial/index.html" } }

return M
