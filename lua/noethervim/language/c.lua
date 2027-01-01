--- C and C++: a CMake project, a Makefile, or one file on its own.

local project = require("noethervim.project")
local meson = require("noethervim.language.meson")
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

local function json(path)
  local ok, value = pcall(vim.json.decode, project.read(path) or "", { luanil = { object = true, array = true } })
  return ok and type(value) == "table" and value or nil
end

--- The CMake project's top directory: the outermost CMakeLists.txt that
--- calls project(). The ones below it belong to it.
---@param path string
---@return string?
function M.cmake_root(path)
  local found
  local dir = project.up(path, { "CMakeLists.txt" })
  while dir do
    local text = project.read(dir .. "/CMakeLists.txt") or ""
    if ("\n" .. text):lower():find("\n%s*project%s*%(") then found = dir end
    if project.exists(dir, ".git") then break end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and project.up(parent, { "CMakeLists.txt" }) or nil
  end
  return found
end

function M.root(path)
  return M.cmake_root(path) or meson.root(path)
    or (project.up(path, { MAKE[1], MAKE[2], MAKE[3], "compile_commands.json", "compile_flags.txt" }))
end

-- ── CMake ────────────────────────────────────────────────────────────

--- The first configure preset a person can choose, with its directory.
---@param root string
---@return { name: string, dir: string }?
local function preset(root)
  local all = {}
  for _, f in ipairs({ "CMakeUserPresets.json", "CMakePresets.json" }) do
    vim.list_extend(all, (json(root .. "/" .. f) or {}).configurePresets or {})
  end
  local by_name = {}
  for _, p in ipairs(all) do by_name[p.name or ""] = p end
  local function dir_of(p, depth)
    if not p or depth > 10 then return nil end
    if p.binaryDir then return p.binaryDir end
    local parents = type(p.inherits) == "table" and p.inherits or { p.inherits }
    for _, name in ipairs(parents) do
      local dir = dir_of(by_name[name], depth + 1)
      if dir then return dir end
    end
  end
  local first
  for _, p in ipairs(all) do
    if p.name and not p.hidden then
      local dir = (dir_of(p, 0) or "${sourceDir}/build"):gsub("%${(%w+)}", {
        sourceDir = root, sourceParentDir = vim.fs.dirname(root), sourceDirName = vim.fs.basename(root),
        presetName = p.name })
      if dir:sub(1, 1) ~= "/" then dir = root .. "/" .. dir end
      local this = { name = p.name, dir = vim.fs.normalize(dir) }
      -- One you have configured is the one you use.
      if project.exists(this.dir, "CMakeCache.txt") then return this end
      first = first or this
    end
  end
  return first
end

--- Where the project at `root` is built, and how to configure it there.
---@param root string
---@return string dir, string[] configure
function M.build_dir(root)
  local chosen = preset(root)
  if chosen then return chosen.dir, { "cmake", "--preset", chosen.name, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" } end
  local newest, at
  for _, pattern in ipairs({ "", "/build", "/build/*", "/cmake-build-*", "/out/build/*" }) do
    for _, cache in ipairs(vim.fn.glob(vim.fn.escape(root, "[]*?") .. pattern .. "/CMakeCache.txt", true, true)) do
      if not at or mtime(cache) > at then newest, at = vim.fs.dirname(cache), mtime(cache) end
    end
  end
  local dir = newest or root .. "/build"
  local cmd = { "cmake", "-S", root, "-B", dir, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" }
  -- A build type of yours stays; a new directory is made for debugging.
  if not newest then table.insert(cmd, "-DCMAKE_BUILD_TYPE=Debug") end
  return dir, cmd
end

---@class noethervim.CMakeTarget
---@field name string
---@field path string  the executable
---@field sources table<string, true>
---@field config? string  the configuration to build, with a generator that has several

--- The executables CMake says the build directory makes, from its File API,
--- or nil when it has to configure first.
---@param root string
---@param build string
---@return noethervim.CMakeTarget[]?
local function targets(root, build)
  local reply = build .. "/.cmake/api/v1/reply"
  local indexes = vim.fn.glob(vim.fn.escape(reply, "[]*?") .. "/index-*.json", true, true)
  table.sort(indexes)
  local index = indexes[#indexes]
  local objects = index and (json(index) or {}).reply or {}
  local model = objects["codemodel-v2"] and json(reply .. "/" .. (objects["codemodel-v2"].jsonFile or ""))
  local files = objects["cmakeFiles-v1"] and json(reply .. "/" .. (objects["cmakeFiles-v1"].jsonFile or ""))
  if not model or not files then return nil end
  for _, input in ipairs(files.inputs or {}) do
    if not input.isExternal and not input.isGenerated then
      local path = input.path:sub(1, 1) == "/" and input.path or root .. "/" .. input.path
      if mtime(path) > mtime(index) then return nil end
    end
  end

  local configs = model.configurations or {}
  local config = configs[1] or {}
  for _, c in ipairs(configs) do
    if c.name == "Debug" then config = c end
  end
  local found = {}
  for _, ref in ipairs(config.targets or {}) do
    local t = json(reply .. "/" .. ref.jsonFile)
    if t and t.type == "EXECUTABLE" and t.artifacts and t.artifacts[1] then
      local function absolute(base, path) return vim.fs.normalize(path:sub(1, 1) == "/" and path or base .. "/" .. path) end
      local sources = {}
      for _, s in ipairs(t.sources or {}) do sources[absolute(root, s.path)] = true end
      found[#found + 1] = { name = t.name, path = absolute(build, t.artifacts[1].path), sources = sources,
        config = #configs > 1 and config.name or nil }
    end
  end
  return found
end

--- Whether `executables` can answer for the project at `root` as it is.
---@param root string
---@return boolean
function M.configured(root)
  return vim.fn.executable("cmake") == 1 and targets(root, (M.build_dir(root))) ~= nil
end

--- Whoever asked while CMake was configuring, by build directory.
local configuring = {} ---@type table<string, fun(...)[]>

--- The executables of the CMake project `path` is in, configuring it when
--- it has not been, or when a CMakeLists.txt changed since. Nothing is built.
---@param path string
---@param done fun(found: noethervim.CMakeTarget[]?, build: string, err: string?)
function M.executables(path, done)
  local root = assert(M.cmake_root(path), "not in a CMake project")
  local build, configure = M.build_dir(root)
  if vim.fn.executable("cmake") ~= 1 then
    return done(nil, build, "This is a CMake project and `cmake` is not installed: https://cmake.org/download/")
  end
  -- The query is an empty file; CMake answers it whenever it configures.
  local query = build .. "/.cmake/api/v1/query"
  vim.fn.mkdir(query, "p")
  for _, object in ipairs({ "codemodel-v2", "cmakeFiles-v1" }) do
    if not project.exists(query, object) then vim.fn.writefile({}, query .. "/" .. object) end
  end
  local found = targets(root, build)
  if found then return done(found, build) end
  if configuring[build] then return table.insert(configuring[build], done) end
  configuring[build] = { done }
  local working = require("noethervim.statusline.busy").start("configuring")
  function done(...)
    local waiting = configuring[build]
    configuring[build] = nil
    working()
    for _, one in ipairs(waiting) do one(...) end
  end
  local commands = project.read(build .. "/compile_commands.json")
  local home = vim.fs.normalize("~") .. "/"
  vim.notify("Configuring with CMake: " .. table.concat(vim.tbl_map(function(a)
    return vim.startswith(a, home) and "~/" .. a:sub(#home + 1) or a
  end, configure), " "))
  vim.system(configure, { cwd = root, text = true }, vim.schedule_wrap(function(r)
    if r.code ~= 0 then
      local out = vim.trim((r.stderr or "") ~= "" and r.stderr or r.stdout or "")
      return done(nil, build, "CMake could not configure this project:\n" .. out:sub(1, 1500))
    end
    -- clangd keeps what it made of a file until told: of one added to the
    -- project just now, that nothing in it can be found.
    if project.read(build .. "/compile_commands.json") ~= commands then
      vim.api.nvim_exec_autocmds("User", { pattern = "NoethervimCMakeConfigured", modeline = false, data = { root = root } })
    end
    found = targets(root, build)
    if not found then
      return done(nil, build, "CMake configured this project and did not list its programs, which needs CMake 3.14 or newer.")
    end
    done(found, build)
  end))
end

--- Why the debugger would find nothing in the program of `path`: a CMake
--- build made without debug information. nil when nothing says so.
---@param path string
---@return string?
function M.undebuggable(path)
  local root = M.cmake_root(path)
  if not root then return nil end
  local build = M.build_dir(root)
  local cache = project.read(build .. "/CMakeCache.txt") or ""
  -- A generator with several configurations builds Debug when asked to.
  if cache:find("\nCMAKE_CONFIGURATION_TYPES:") then return nil end
  local kind = cache:match("\nCMAKE_BUILD_TYPE:%w+=([^\r\n]*)") or ""
  if kind == "Debug" or kind == "RelWithDebInfo" then return nil end
  for flags in cache:gmatch("\nCMAKE_CX?X?_FLAGS:%w+=([^\r\n]*)") do
    if (" " .. flags):find(" %-g") then return nil end
  end
  return ("%s is %s, which a debugger cannot use. Run `cmake -B %s -DCMAKE_BUILD_TYPE=Debug`."):format(
    vim.fs.basename(build) .. "/", kind == "" and "built without a build type" or "a " .. kind .. " build",
    vim.fn.fnamemodify(build, ":~:."))
end

--- The command that builds `target`.
---@param target noethervim.CMakeTarget
---@param build string
---@return string
function M.build_command(target, build)
  return ("cmake --build %s --parallel --target %s"):format(esc(build), esc(target.name))
    .. (target.config and " --config " .. target.config or "")
end

local function cmake(ctx, done)
  local root = assert(M.cmake_root(ctx.path))
  M.executables(ctx.path, function(found, build, err)
    if not found then return done({ error = err }) end
    if #found == 0 then
      return done({ cmd = "cmake --build " .. esc(build) .. " --parallel", cwd = root,
        note = "Built only: this project has no program to run (add_executable)." })
    end
    -- The program this file is part of, before any other.
    local mine = vim.tbl_filter(function(t) return t.sources[ctx.path] ~= nil end, found)
    local items = {} ---@type { label: string, plan: noethervim.RunPlan }[]
    -- A source in no target, with a main() of its own.
    local stray = #mine == 0 and not ctx.path:find("%.[hH][px+]*$") and not ctx.path:find("CMakeLists%.txt$")
      and ctx.text():find("%f[%w]main%s*%(") ~= nil
    for i, t in ipairs(#mine > 0 and mine or found) do
      local cmd = M.build_command(t, build)
      items[i] = { label = t.name, plan = { cwd = root, build = cmd, program = t.path, takes = t.name,
        cmd = cmd .. " && " .. esc(t.path) .. args(ctx, t.name) } }
    end
    if stray then
      local compile, program, cwd = M.compile(ctx.path, ctx.ft)
      table.insert(items, 1, { label = vim.fs.basename(ctx.path) .. " on its own (in no target of CMakeLists.txt)",
        plan = { cmd = compile .. " && " .. esc(program) .. args(ctx, ctx.itself), cwd = cwd, build = compile, program = program,
          takes = ctx.itself } })
    end
    if #items == 1 then return done(items[1].plan) end
    -- A stray file's answer is its own: the project's would leave it out.
    done({ choose = { prompt = "Which program?", own = stray, items = items } })
  end)
end

-- ── Make, and one file ───────────────────────────────────────────────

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

local function make(ctx, done)
  local root, name = project.up(ctx.path, MAKE)
  if not root then return false end
  local text = "\n" .. (project.read(root .. "/" .. name) or "")
  -- The file is a program with a target of its own name: a test, a tool.
  local own = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  if ctx.text():find("%f[%w]main%s*%(") and text:find("\n" .. vim.pesc(own) .. "%s*:[^=]") and own ~= "main" then
    local build, program = "make " .. esc(own), root .. "/" .. own
    done({ cmd = build .. " && " .. esc("./" .. own) .. args(ctx, own), cwd = root, build = build, program = program, takes = own })
    return true
  end
  if text:find("\nrun%s*:[^=]") or text:find("\nrun%s*:$") then
    local given = ctx.given("make run")
    done({ cmd = "make && make run" .. (given ~= "" and " ARGS=" .. esc(given) or ""), cwd = root, takes = "make run",
      build = "make", program = function() return M.newest_program(root) end })
  else
    done({ cmd = "make", cwd = root, build = "make", program = function() return M.newest_program(root) end,
      note = "Built only: add a `run:` target to the Makefile to run the program." })
  end
  return true
end

function M.project(ctx, done)
  if M.cmake_root(ctx.path) then return cmake(ctx, done) end
  if make(ctx, done) then return end
  if meson.root(ctx.path) then return meson.project(ctx, done) end
  done({ error = "No C or C++ project here (looked for CMakeLists.txt, a Makefile and meson.build)." })
end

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

--- Outside CMake the project's own command runs its tests.
---@param path string
---@return noethervim.RunPlan?
local function tests_command(path)
  if M.cmake_root(path) then return nil end
  local root, name = project.up(path, MAKE)
  if not root then return meson.tests(path) end
  local text = "\n" .. (project.read(root .. "/" .. name) or "") .. "\n"
  for _, target in ipairs({ "test", "check" }) do
    if text:find("\n" .. target .. "%s*::?[^=]") then return { cmd = "make " .. target, cwd = root, says = "make " .. target } end
  end
end

function M.ready(kind, ctx)
  if kind ~= "test" then return nil end
  local own = tests_command(ctx.path)
  if own and own.says == "meson test" and vim.fn.executable("meson") ~= 1 then return meson.MISSING end
  if own then return nil end
  if not M.cmake_root(ctx.path) then
    return ("C and C++ tests need a CMake project%s. `:help noethervim-cmake` has an example to copy.")
      :format(project.up(ctx.path, MAKE) and ", or a `test:` target in the Makefile" or "")
  end
  if vim.fn.executable("ctest") ~= 1 then return "Running tests needs CMake: https://cmake.org/download/" end
end

--- A file that includes a test framework holds tests, whatever its name.
---@param path string
---@return boolean
function M.uses_framework(path)
  if not path:find("%.c[pcx+]*$") then return false end
  local fd = io.open(path, "r")
  local text = fd and fd:read(8192) or ""
  if fd then fd:close() end
  for header in text:gmatch('#%s*include%s*[<"]([^>"]+)') do
    if header:find("^gtest/") or header:find("^gmock/") or header:find("^catch2/") or header:find("doctest%.h$")
      or header:find("^catch_amalgamated") or header:find("^CppUTest/") then return true end
  end
  return false
end

--- By CTest itself, when they are programs registered with add_test() and
--- use no test framework: there is nothing in the source then that says
--- where a test is.
function M.tests(ctx, done, still)
  local root = M.cmake_root(ctx.path)
  if not root then return done(tests_command(ctx.path)) end
  if still and not M.configured(root) then return done(nil) end
  M.executables(ctx.path, function(found, build, err)
    if err then return done({ error = err }) end
    for _, target in ipairs(found or {}) do
      for source in pairs(target.sources) do
        if M.uses_framework(source) then return done(nil) end
      end
    end
    if not (project.read(build .. "/CTestTestfile.cmake") or ""):find("add_test", 1, true)
      and #vim.fn.glob(vim.fn.escape(build, "[]*?") .. "/*/CTestTestfile.cmake", true, true) == 0 then
      return done({ error = "This CMake project registers no tests. Its top CMakeLists.txt needs `enable_testing()`, and "
        .. "an `add_test()` for each test program." })
    end
    done({ cwd = root, says = "ctest", cmd = ("cmake --build %s --parallel && ctest --test-dir %s --output-on-failure"):format(
      esc(build), esc(build)) })
  end)
end

function M.file(ctx, done)
  if M.cmake_root(ctx.path) or project.up(ctx.path, MAKE) or meson.root(ctx.path) then
    return M.project(ctx, done)
  end
  if ctx.path:find("%.h[px]*$") then return done({ error = "A header is not a program. Run the file with `main()`." }) end
  local compile, program, cwd, others = M.compile(ctx.path, ctx.ft)
  done({ cmd = compile .. " && " .. esc(program) .. args(ctx, ctx.itself), cwd = cwd,
    build = compile, program = program, takes = ctx.itself,
    note = #others > 0 and ("Compiled together with %s, whose header it includes. A program of several files usually "
      .. "has a CMakeLists.txt."):format(table.concat(vim.tbl_map(vim.fs.basename, others), ", ")) or nil })
end

function M.preview(ctx)
  if M.cmake_root(ctx.path) then return "builds with CMake, then starts the program this file is in" end
  if project.up(ctx.path, MAKE) then return "builds with make, then starts the newest program" end
  if meson.root(ctx.path) then return "builds with Meson, then starts the program this file is in" end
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
  local root = M.cmake_root(path)
  if root then
    if vim.fn.executable("cmake") ~= 1 then
      return { id = "project", state = "missing", text = "a CMake project, but CMake is not installed",
        link = "https://cmake.org/download/", cwd = root }
    end
    local build = M.build_dir(root)
    local name = ("\n" .. (project.read(root .. "/CMakeLists.txt") or "")):match("\n%s*[pP][rR][oO][jJ][eE][cC][tT]%s*%(%s*([%w_.-]+)")
      or vim.fs.basename(root)
    if not project.exists(build, "CMakeCache.txt") then
      return { id = "project", state = "ok", cwd = root, text = name .. " (CMake), set up when you first run it" }
    end
    return { id = "project", state = "ok", cwd = root, text = ("%s (CMake), built in %s"):format(name, vim.fs.relpath(root, build) or build) }
  end
  root = M.root(path)
  if root and not project.up(path, MAKE) and meson.root(path) then
    if vim.fn.executable("meson") ~= 1 then
      return { id = "project", state = "missing", text = "a Meson project, but Meson is not installed", link = meson.LINK, cwd = root }
    end
    local dir, ready = meson.build_dir(root)
    return { id = "project", state = "ok", cwd = root, text = ("%s (Meson), %s"):format(meson.name(root),
      ready and "built in " .. (vim.fs.relpath(root, dir) or dir) or "set up when you first run it") }
  end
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
