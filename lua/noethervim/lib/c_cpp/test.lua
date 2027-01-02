--- neotest-ctest, with the project built before its tests run. CTest runs
--- what is built: after an edit the last build's tests, and in a fresh
--- clone nothing at all.

local M = {}

local function say(text, level)
  vim.schedule(function() vim.notify(require("noethervim.util").shown(text), level or vim.log.levels.WARN, { title = "Tests" }) end)
end

--- Configure and build the CMake project of `path`, from one of neotest's
--- tasks.
---@param path string
---@return string? build the directory CTest runs in; nil when it has said why not
local function build(path)
  local nio, cmake = require("nio"), require("noethervim.languages.c.cmake")
  nio.scheduler()
  if not cmake.root(path) then return nil end
  local configured = nio.control.future()
  cmake.executables(path, function(found, dir, err) configured.set({ dir = dir, err = not found and err or nil }) end)
  local answer = configured.wait()
  if answer.err then return say(answer.err) end

  local done = require("noethervim.statusline.busy").start("building")
  local built = nio.control.future()
  vim.system({ "cmake", "--build", answer.dir, "--parallel" }, { text = true }, vim.schedule_wrap(built.set))
  local out = built.wait()
  done()
  nio.scheduler()
  if out.code ~= 0 then
    require("noethervim.lib.shared.debug").show_errors(out, answer.dir, "Build for the tests")
    return say("Build failed, no tests ran. Press `]q` / `[q` to navigate errors.")
  end
  if not vim.uv.fs_stat(answer.dir .. "/CTestTestfile.cmake") then
    return say("This CMake project registers no tests. Its top CMakeLists.txt needs `enable_testing()`, and "
      .. "each test program `add_test()` or its framework's discover function.")
  end
  return answer.dir
end

local patch = require("noethervim.lib.shared.tests").patch

--- A TEST_P is one test here, and CTest has one for each of its values. The
--- plugin works the values out from the source, which it can for a list of
--- numbers; the others it called skipped, or did not show.
local function parametrised()
  local gtest, ctest = require("neotest-ctest.framework.gtest"), require("neotest-ctest.ctest")
  -- In the query, and not in the functions it is given to: neotest reads the
  -- files in a process of its own.
  for find, put in pairs({ ['@namespace.name "TEST_P"'] = '@namespace.name "no macro"', ['"TEST" "TEST_F"'] = '"TEST" "TEST_F" "TEST_P"' }) do
    gtest.tests_query = patch("neotest-ctest", gtest.tests_query, find, put, "GoogleTest's TEST_P is not found or not run")
  end
  local errors = gtest.parse_errors

  --- The TEST_P a CTest name belongs to: "Values/Suite.Name/3".
  local function source_name(name) return name:match("^[%w_]+/([%w_]+%.[%w_]+)/") or name:match("^([%w_]+%.[%w_]+)/") end

  -- The plugin reads the first failure of an output, and here are several.
  function gtest.parse_errors(output)
    local all = {}
    for one, value in (output .. "\n"):gmatch("(%[%s+RUN%s+%].-%[%s+FAILED%s+%])([^\n]*)") do
      value = value:match("GetParam%(%) = (.+) %(%d+ ms%)")
      for _, err in ipairs(errors(one)) do
        if value and not value:find("^%d+%-byte object") then err.message = "With " .. value .. ":\n" .. err.message end
        all[#all + 1] = err
      end
    end
    return all
  end

  local testcases, results = ctest.testcases, ctest.parse_test_results
  function ctest:testcases()
    local all = testcases(self)
    for name, case in pairs(vim.deepcopy(all)) do
      local test = source_name(name)
      if test and all[test] then
        all[test].index = all[test].index .. "," .. case.index
      elseif test then
        all[test] = { index = tostring(case.index), executable = case.executable, args = vim.tbl_map(function(arg)
          return (arg:gsub("^%-%-gtest_filter=.*", "--gtest_filter=" .. test .. "/*:*/" .. test .. "/*"))
        end, case.args) }
      end
    end
    return all
  end
  function ctest:parse_test_results()
    local all = results(self)
    for name, case in pairs(vim.deepcopy(all)) do
      local test = source_name(name)
      if test then
        local sum = all[test] or { status = case.status, time = 0, output = "" }
        sum.time = sum.time + case.time
        if case.status == "fail" then
          sum.output = (sum.status == "fail" and sum.output or "") .. case.output .. "\n"
          sum.status = "fail"
        elseif case.status == "run" and sum.status ~= "fail" then
          sum.status = "run"
        end
        all[test] = sum
      end
    end
    return all
  end
end

---@return table adapter
function M.adapter()
  local adapter = require("neotest-ctest").setup({
    dap_adapter = "codelldb",
    is_test_file = function(path) return require("noethervim.languages.c.cmake").uses_framework(path) end,
    root = function(dir) return require("noethervim.languages.c.cmake").root(dir) end,
  })

  -- An anchor before an optional node never matches with the current C++
  -- grammar, so no doctest or Catch2 test was found.
  for _, name in ipairs({ "doctest", "catch2" }) do
    local framework = require("neotest-ctest.framework." .. name)
    framework.tests_query = patch("neotest-ctest", framework.tests_query, "%(argument_list%s+%.%s+%(identifier%)%s*%?",
      "(argument_list (identifier) ?", "tests written with " .. name .. " may not be found")
  end

  parametrised()
  local ctest = require("neotest-ctest.ctest")
  local new = ctest.new
  local dir ---@type string?
  local built ---@type { round: integer, root: string? }?  what `dir` was built for
  -- The build directory itself: the plugin takes the first one it finds
  -- with a CTest file, which can be a dependency's.
  ctest.new = function(self, cwd)
    local session = new(self, cwd)
    session._test_dir = dir or session._test_dir
    return session
  end
  return require("noethervim.lib.shared.tests").before(adapter, function(args)
    local path = args.tree:data().path
    local round, root = require("noethervim.lib.shared.tests").round, require("noethervim.languages.c.cmake").root(path)
    if built and built.round == round and built.root == root then return dir ~= nil end
    dir = build(path)
    built = { round = round, root = root }
    return dir ~= nil
  end)
end

return M
