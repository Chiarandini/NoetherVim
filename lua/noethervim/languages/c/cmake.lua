--- A CMake project: where it is built, and what it makes, as CMake itself
--- says through its File API.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.languages.c.cmake: noethervim.BuildSystem
local M = { name = "CMake", exe = "cmake", link = "https://cmake.org/download/" }

M.MISSING = "This is a CMake project. " .. require("noethervim.language").absent("`cmake`", M.link)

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

--- The CMake project's top directory: the outermost CMakeLists.txt that
--- calls project(). The ones below it belong to it.
---@param path string
---@return string?
function M.root(path)
  local found
  for dir in project.climb(path, { "CMakeLists.txt" }) do
    local text = project.read(dir .. "/CMakeLists.txt") or ""
    if ("\n" .. text):lower():find("\n%s*project%s*%(") then found = dir end
  end
  return found
end

--- The first configure preset a person can choose, with its directory.
---@param root string
---@return { name: string, dir: string }?
local function preset(root)
  local all = {}
  for _, f in ipairs({ "CMakeUserPresets.json", "CMakePresets.json" }) do
    vim.list_extend(all, (project.json(root .. "/" .. f) or {}).configurePresets or {})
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
---@return string dir, boolean ready, string[] configure
function M.build_dir(root)
  local chosen = preset(root)
  if chosen then return chosen.dir, project.exists(chosen.dir, "CMakeCache.txt") ~= nil, { "cmake", "--preset", chosen.name, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" } end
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
  return dir, newest ~= nil, cmd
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
  local objects = index and (project.json(index) or {}).reply or {}
  local model = objects["codemodel-v2"] and project.json(reply .. "/" .. (objects["codemodel-v2"].jsonFile or ""))
  local files = objects["cmakeFiles-v1"] and project.json(reply .. "/" .. (objects["cmakeFiles-v1"].jsonFile or ""))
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
    local t = project.json(reply .. "/" .. ref.jsonFile)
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
  return vim.fn.executable(M.exe) == 1 and targets(root, (M.build_dir(root))) ~= nil
end

--- Whoever asked while CMake was configuring, by build directory.
local configuring = {} ---@type table<string, fun(...)[]>

--- The executables of the CMake project `path` is in, configuring it when
--- it has not been, or when a CMakeLists.txt changed since. Nothing is built.
---@param path string
---@param done fun(found: noethervim.CMakeTarget[]?, build: string, err: string?)
function M.executables(path, done)
  local root = assert(M.root(path), "not in a CMake project")
  local build, _, configure = M.build_dir(root)
  if vim.fn.executable(M.exe) ~= 1 then return done(nil, build, M.MISSING) end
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
      vim.api.nvim_exec_autocmds("User", { pattern = "NoethervimProjectConfigured", modeline = false, data = { root = root } })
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
  local root = M.root(path)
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

--- The same, from a language's function.
---@param ctx noethervim.RunContext
---@return noethervim.CMakeTarget[]? found, string build, string? err
function M.await_executables(ctx)
  local got = ctx.await(function(done) M.executables(ctx.path, function(...) done({ found = (...), build = select(2, ...), err = select(3, ...) }) end) end)
  return got.found, got.build, got.err
end

--- What running means for `ctx`: the program its file is in, else the
--- project's. Configures the project first when that is needed.
function M.project(ctx)
  local root = assert(M.root(ctx.path))
  local found, build, err = M.await_executables(ctx)
  if not found then return { error = err } end
  if #found == 0 then
    return { cmd = "cmake --build " .. esc(build) .. " --parallel", cwd = root, takes = false,
      note = "Built only: this project has no program to run (add_executable)." }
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
    local compile, program, cwd = require("noethervim.languages.c.project").compile(ctx.path, ctx.ft)
    table.insert(items, 1, { label = vim.fs.basename(ctx.path) .. " on its own (in no target of CMakeLists.txt)",
      plan = { cmd = compile .. " && " .. esc(program) .. args(ctx, ctx.itself), cwd = cwd, build = compile, program = program,
        takes = ctx.itself } })
  end
  if #items == 1 then return items[1].plan end
  -- A stray file's answer is its own: the project's would leave it out.
  return { choose = { prompt = "Which program?", own = stray, items = items } }
end

--- What the project at `root` is called.
---@param root string
---@return string
function M.title(root)
  return ("\n" .. (project.read(root .. "/CMakeLists.txt") or "")):match("\n%s*[pP][rR][oO][jJ][eE][cC][tT]%s*%(%s*([%w_.-]+)")
    or vim.fs.basename(root)
end

--- Set the project at `root` up. `done` gets what went wrong.
---@param root string
---@param done fun(err?: string)
function M.setup(root, done)
  M.executables(root .. "/CMakeLists.txt", function(_, _, err) done(err) end)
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
---@param ctx noethervim.RunContext
---@return noethervim.RunPlan?
function M.tests(ctx)
  local root = assert(M.root(ctx.path))
  if ctx.looking and not M.configured(root) then return nil end
  local found, build, err = M.await_executables(ctx)
  if err then return { error = err } end
  for _, target in ipairs(found or {}) do
    for source in pairs(target.sources) do
      if M.uses_framework(source) then return nil end
    end
  end
  if not (project.read(build .. "/CTestTestfile.cmake") or ""):find("add_test", 1, true)
    and #vim.fn.glob(vim.fn.escape(build, "[]*?") .. "/*/CTestTestfile.cmake", true, true) == 0 then
    return { error = "This CMake project registers no tests. Its top CMakeLists.txt needs `enable_testing()`, and "
      .. "an `add_test()` for each test program." }
  end
  return { cwd = root, says = "ctest", cmd = ("cmake --build %s --parallel && ctest --test-dir %s --output-on-failure"):format(
    esc(build), esc(build)) }
end

return M
