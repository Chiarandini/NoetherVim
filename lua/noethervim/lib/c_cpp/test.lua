--- neotest-ctest, with the project built before its tests run. CTest runs
--- what is built: after an edit the last build's tests, and in a fresh
--- clone nothing at all.

local M = {}

local function say(text, level)
  vim.schedule(function() vim.notify(text, level or vim.log.levels.WARN, { title = "Tests" }) end)
end

--- Configure and build the CMake project of `path`, from one of neotest's
--- tasks.
---@param path string
---@return string? build the directory CTest runs in; nil when it has said why not
local function build(path)
  local nio, c = require("nio"), require("noethervim.language.c")
  nio.scheduler()
  if not c.cmake_root(path) then return nil end
  local configured = nio.control.future()
  c.executables(path, function(found, dir, err) configured.set({ dir = dir, err = not found and err or nil }) end)
  local answer = configured.wait()
  if answer.err then return say(answer.err) end

  say("Building ...", vim.log.levels.INFO)
  local built = nio.control.future()
  vim.system({ "cmake", "--build", answer.dir, "--parallel" }, { text = true }, vim.schedule_wrap(built.set))
  local out = built.wait()
  nio.scheduler()
  if out.code ~= 0 then
    require("noethervim.language.debug").show_errors(out, answer.dir)
    return say("No tests ran: the build failed. Its errors are in the list below; ]q goes to the next.")
  end
  if not vim.uv.fs_stat(answer.dir .. "/CTestTestfile.cmake") then
    return say("This CMake project registers no tests with CTest: its top CMakeLists.txt needs enable_testing(), and "
      .. "each test program add_test() or its framework's discover function.")
  end
  return answer.dir
end

--- A file that includes a test framework holds tests, whatever its name:
--- the plugin takes only names ending in `_test`.
---@param path string
---@return boolean
local function is_test_file(path)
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

---@return table adapter
function M.adapter()
  local adapter = require("neotest-ctest").setup({
    dap_adapter = "codelldb",
    is_test_file = is_test_file,
    root = function(dir) return require("noethervim.language.c").cmake_root(dir) end,
  })

  -- An anchor before an optional node never matches with the current C++
  -- grammar, so no doctest or Catch2 test was found.
  for _, name in ipairs({ "doctest", "catch2" }) do
    local framework = require("neotest-ctest.framework." .. name)
    framework.tests_query = framework.tests_query:gsub("%(argument_list%s+%.%s+%(identifier%)%s*%?",
      "(argument_list (identifier) ?")
  end

  local ctest = require("neotest-ctest.ctest")
  local new, build_spec = ctest.new, adapter.build_spec
  local dir ---@type string?
  -- The build directory itself: the plugin takes the first one it finds
  -- with a CTest file, which can be a dependency's.
  ctest.new = function(self, cwd)
    local session = new(self, cwd)
    session._test_dir = dir or session._test_dir
    return session
  end
  adapter.build_spec = function(args)
    dir = build(args.tree:data().path)
    return dir and build_spec(args) or nil
  end
  return adapter
end

return M
