--- C and C++: a project of CMake, Meson or Make, or one file on its own.

local project = require("noethervim.project")
local cmake, meson = require("noethervim.language.cmake"), require("noethervim.language.meson")
local esc = vim.fn.shellescape

---@class noethervim.language.c: noethervim.Language
local M = { name = "C/C++", fts = { "c", "cpp", "objc", "cmake" } }

M.debugger = { package = "codelldb" }

-- The last two are what assert() prints, on macOS and on Linux.
M.errors = [[%f:%l:%c: %trror: %m,%f:%l:%c: fatal %trror: %m,%EAssertion failed: %m\, function %.%#\, file %f\, line %l.,%E%.%#: %f:%l: %.%#: Assertion %m]]

M.install = vim.fn.has("mac") == 1 and { text = "Apple's compilers: xcode-select --install",
  cmd = "xcode-select --install", link = "https://developer.apple.com/xcode/resources/" }
  or { text = "GCC, usually your package manager's `gcc` and `g++`, or Clang", link = "https://gcc.gnu.org/install/binaries.html" }

local MAKE = { "GNUmakefile", "Makefile", "makefile" }

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

local function mtime(path)
  local stat = path and vim.uv.fs_stat(path)
  return stat and stat.mtime.sec + stat.mtime.nsec / 1e9 or 0
end

-- ── Make ─────────────────────────────────────────────────────────────

--- The program a Makefile built. It does not say where, so: the compiled
--- program in the project that was written last.
---@param root string
---@return string? program, string? err
function M.newest_program(root)
  local newest, at
  for name, kind in vim.fs.dir(root, { depth = 3, skip = function(dir) return not dir:find("^%.") and dir ~= "node_modules" end }) do
    local path = root .. "/" .. name
    if kind == "file" and vim.fn.executable(path) == 1 and (not at or mtime(path) > at) then
      local fd = io.open(path, "rb")
      local magic = fd and fd:read(4) or ""
      if fd then fd:close() end
      -- ELF, and Mach-O in its two forms. Scripts are executable as well.
      if magic == "\127ELF" or magic == "\207\250\237\254" or magic == "\202\254\186\190" then
        newest, at = path, mtime(path)
      end
    end
  end
  if newest then return newest end
  return nil, "`make` built no program below " .. vim.fn.fnamemodify(root, ":~") .. "."
end

---@type noethervim.BuildSystem
local make = { name = "Make", exe = "make", link = "https://www.gnu.org/software/make/" }

function make.root(path) return (project.up(path, MAKE)) end

function make.project(ctx, done)
  local root, name = assert(project.up(ctx.path, MAKE))
  local text = "\n" .. (project.read(root .. "/" .. name) or "")
  -- The file is a program with a target of its own name: a test, a tool.
  local own = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  if ctx.text():find("%f[%w]main%s*%(") and text:find("\n" .. vim.pesc(own) .. "%s*:[^=]") and own ~= "main" then
    local build, program = "make " .. esc(own), root .. "/" .. own
    return done({ cmd = build .. " && " .. esc("./" .. own) .. args(ctx, own), cwd = root, build = build, program = program, takes = own })
  end
  if text:find("\nrun%s*:[^=]") or text:find("\nrun%s*:$") then
    local given = ctx.given("make run")
    done({ cmd = "make && make run" .. (given ~= "" and " ARGS=" .. esc(given) or ""), cwd = root, takes = "make run",
      build = "make", program = function() return M.newest_program(root) end })
  else
    done({ cmd = "make", cwd = root, build = "make", program = function() return M.newest_program(root) end,
      note = "Built only: add a `run:` target to the Makefile to run the program." })
  end
end

--- The target that runs the tests, when the Makefile has one.
function make.tests(ctx, done)
  local root, name = assert(project.up(ctx.path, MAKE))
  local text = "\n" .. (project.read(root .. "/" .. name) or "") .. "\n"
  for _, target in ipairs({ "test", "check" }) do
    if text:find("\n" .. target .. "%s*::?[^=]") then
      return done({ cmd = "make " .. target, cwd = root, says = "make " .. target })
    end
  end
  done(nil)
end

-- ── Whichever it is ──────────────────────────────────────────────────

--- What builds a C or C++ project.
---@class noethervim.BuildSystem
---@field name string
---@field exe string
---@field link string  where to get it
---@field MISSING? string  what to say when it is not installed
---@field root fun(path: string): string?  the project's top directory
---@field title? fun(root: string): string
---@field build_dir? fun(root: string): string, boolean, string[]  where it is built, whether that is set up, and the command that does it
---@field setup? fun(root: string, done: fun(err?: string))
---@field project fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan))
---@field tests fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan?), still?: boolean)

--- What builds the project `path` is in, and its top directory. Of several
--- the first counts: a Makefile beside the others usually starts them.
---@param path string
---@return noethervim.BuildSystem? system, string? root
function M.system(path)
  for _, system in ipairs({ cmake, meson, make }) do
    local root = system.root(path)
    if root then return system, root end
  end
end

function M.root(path)
  local system, root = M.system(path)
  if system and system ~= make then return root end
  return (project.up(path, { MAKE[1], MAKE[2], MAKE[3], "compile_commands.json", "compile_flags.txt" }))
end

function M.project(ctx, done)
  local system = M.system(ctx.path)
  if system then return system.project(ctx, done) end
  done({ error = "No C or C++ project here (looked for CMakeLists.txt, meson.build and a Makefile)." })
end

function M.tests(ctx, done, still)
  local system = M.system(ctx.path)
  if not system then return done(nil) end
  system.tests(ctx, done, still)
end

-- ── One file ─────────────────────────────────────────────────────────

--- The sources beside `path` it needs: for each `#include "x.h"`, the x.c
--- next to it, and what that one needs in turn. A file with a main() of its
--- own is another program, and is left out.
---@param path string
---@return string[]
local function partners(path)
  local found, seen, queue = {}, { [path] = true }, { path }
  while #queue > 0 do
    local from = table.remove(queue)
    local dir = vim.fs.dirname(from)
    for header in (project.read(from) or ""):gmatch('#%s*include%s*"([^"]+)%.[hH][px+]*"') do
      for _, ext in ipairs({ ".c", ".cpp", ".cc", ".cxx" }) do
        local source = vim.fs.normalize(dir .. "/" .. header .. ext)
        if not seen[source] and project.exists(source) then
          seen[source] = true
          if not (project.read(source) or ""):find("%f[%w]main%s*%(") then
            found[#found + 1] = source
            queue[#queue + 1] = source
          end
        end
      end
    end
  end
  return found
end

--- The compile command for a file outside any project, and the program it
--- makes. The debugger builds with it too.
---@param path string
---@param ft string
---@return string cmd, string program, string cwd, string[] others  the sources compiled along with it
function M.compile(path, ft)
  local program = require("noethervim.run").scratch(path)
  local cpp = ft == "cpp"
  -- The standard clangd assumes when nothing tells it, so that the editor
  -- and the compiler agree about the file.
  local flags = cpp and "-std=c++17 -g -Wall" or "-g -Wall"
  local cwd = vim.fs.dirname(path)
  local given = project.up(path, { "compile_flags.txt" })
  if given then
    cwd = given
    flags = "-g"
    for line in ((project.read(given .. "/compile_flags.txt") or "") .. "\n"):gmatch("(.-)\r?\n") do
      if vim.trim(line) ~= "" then flags = flags .. " " .. esc(vim.trim(line)) end
    end
  end
  local compiler = cpp and (vim.env.CXX or "c++") or (vim.env.CC or "cc")
  -- Only C on Linux needs -lm named, and naming it costs nothing elsewhere.
  local others = partners(path)
  local sources = table.concat(vim.tbl_map(esc, { path, unpack(others) }), " ")
  return ("%s %s %s -o %s%s"):format(compiler, flags, sources, esc(program), cpp and "" or " -lm"), program, cwd, others
end

function M.ready(kind, ctx)
  if kind ~= "test" then return nil end
  local system = M.system(ctx.path)
  if system == make then
    local own
    make.tests(ctx, function(plan) own = plan end)
    if own then return nil end
  elseif system then
    return vim.fn.executable(system.exe) ~= 1 and system.MISSING or nil
  end
  return ("C and C++ tests need a CMake project%s. `:help noethervim-cmake` has an example to copy.")
    :format(system and ", or a `test:` target in the Makefile" or "")
end

function M.file(ctx, done)
  if M.system(ctx.path) then return M.project(ctx, done) end
  if ctx.path:find("%.h[px]*$") then return done({ error = "A header is not a program. Run the file with `main()`." }) end
  local compile, program, cwd, others = M.compile(ctx.path, ctx.ft)
  done({ cmd = compile .. " && " .. esc(program) .. args(ctx, ctx.itself), cwd = cwd,
    build = compile, program = program, takes = ctx.itself,
    note = #others > 0 and ("Compiled together with %s, whose header it includes. A program of several files usually "
      .. "has a CMakeLists.txt."):format(table.concat(vim.tbl_map(vim.fs.basename, others), ", ")) or nil })
end

function M.preview(ctx)
  local system = M.system(ctx.path)
  if system == make then return "builds with make, then starts the newest program" end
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
  local system, top = M.system(path)
  if system and top and system.build_dir then
    if vim.fn.executable(system.exe) ~= 1 then
      return { id = "project", state = "missing", text = ("a %s project, but %s is not installed"):format(system.name, system.name),
        link = system.link, cwd = top }
    end
    local dir, ready = system.build_dir(top)
    return { id = "project", state = "ok", cwd = top, text = ("%s (%s), %s"):format(system.title(top), system.name,
      ready and "built in " .. (vim.fs.relpath(top, dir) or dir) or "set up when you first run it") }
  end
  local root = M.root(path)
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
  local path = project.find(M.root(ctx.path) or ctx.dir, names)
  return path and { path = path } or nil
end

function M.code_file(ctx)
  local name = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  local stem = name:match("^test_(.+)$") or name:match("^(.+)_tests?$") or name:match("^(.+)Test$")
  if not stem then return nil end
  return project.find(M.root(ctx.path) or ctx.dir, vim.tbl_map(function(ext) return stem .. ext end, SOURCES)) or false
end

function M.start()
  return { help = "noethervim-cmake", link = "https://cmake.org/cmake/help/latest/guide/tutorial/index.html" }
end

M.commands = { { ":LspClangdSwitchSourceHeader", "from the source to its header, and back" } }

M.learn = { { "Learn C++", "https://www.learncpp.com/" }, { "Beej's guide to C", "https://beej.us/guide/bgc/" },
  { "The CMake tutorial", "https://cmake.org/cmake/help/latest/guide/tutorial/index.html" } }

return M
