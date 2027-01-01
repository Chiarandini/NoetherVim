--- The Jest and Vitest adapters, run from the package a test is in, whose
--- configuration is then found, and not from where Neovim was started.

local M = {}

--- The package around `path`, when `runner` runs its tests: by what it, or
--- the workspace above it, has installed.
---@param runner "jest"|"vitest"
---@param path string
---@return string? root
local function package_of(runner, path)
  local project = require("noethervim.project")
  local root = project.up(path, { "package.json" })
  if not root then return nil end
  local pkg = project.package(root) or {}
  if (pkg.devDependencies or {})[runner] or (pkg.dependencies or {})[runner] then return root end
  -- A workspace may keep the runner at its top, for a package that names
  -- none of its own.
  local other = runner == "jest" and "vitest" or "jest"
  if (pkg.devDependencies or {})[other] or (pkg.dependencies or {})[other] then return nil end
  return project.node_bin(path, runner) and root or nil
end

--- Whether a path is a test that `runner` runs. The plugins' own answer also
--- reads a package.json in the working directory, and reports an error for
--- every file when there is none.
---@param runner "jest"|"vitest"
---@return fun(path?: string): boolean
local function is_test_file(runner)
  return function(path)
    if not path or not path:find("%.[cm]?[jt]sx?$") then return false end
    if not (path:find("/__tests__/", 1, true) or path:find("%.test%.%w+$") or path:find("%.spec%.%w+$")) then return false end
    return package_of(runner, path) ~= nil
  end
end

--- The name of a test, or of a group of them, as Vitest's regular
--- expression. Vitest 5 joins the names of the groups with " > " where the
--- versions before had a space, and the plugin writes the space: one test
--- run alone was then skipped.
---@param tree table neotest's, at the test or the group
---@return string?
function M.vitest_pattern(tree)
  local node, names = tree, {}
  while node and node:data().type ~= "file" and node:data().type ~= "dir" do
    table.insert(names, 1, (node:data().name:gsub("[%^%$%(%)%[%]%{%}%.%*%+%-%?%/%|\\]", "\\%0"):gsub(" ", "\\s")))
    node = node:parent()
  end
  if #names == 0 then return nil end
  return "^\\s?" .. table.concat(names, "(?: >)?\\s") .. (tree:data().type == "test" and "$" or "")
end

--- Put our pattern in the place of the plugin's.
local function name_tests(adapter)
  local build_spec = adapter.build_spec
  adapter.build_spec = function(args)
    local spec, pattern = build_spec(args), args.tree and M.vitest_pattern(args.tree)
    if not spec or not pattern then return spec end
    for _, words in ipairs({ spec.command, type(spec.strategy) == "table" and spec.strategy.args or {} }) do
      for i, word in ipairs(words) do
        if word:find("^%-%-testNamePattern=") then words[i] = "--testNamePattern=" .. pattern end
      end
    end
    return spec
  end
end

--- A test being debugged: no time limit, since it counts the time spent at a
--- breakpoint and the test then fails, and no stepping into the runner.
---@param adapter table
---@param limits string[]
local function for_debugging(adapter, limits)
  local build_spec = adapter.build_spec
  adapter.build_spec = function(args)
    local spec = build_spec(args)
    if spec and args.strategy == "dap" and type(spec.strategy) == "table" then
      vim.list_extend(spec.strategy.args, limits)
      spec.strategy.skipFiles = require("noethervim.lib.web_dev.debug").SKIP
    end
    return spec
  end
end

---@return table[]
function M.adapters()
  local function cwd(path) return require("noethervim.language.web").root(path) end
  local adapters = { require("neotest-jest")({ cwd = cwd }), require("neotest-vitest")({ cwd = cwd }) }
  adapters[1].is_test_file, adapters[2].is_test_file = is_test_file("jest"), is_test_file("vitest")
  -- Each claims only a package it runs. The plugins claim any package, and
  -- "all the tests here" then went to whichever had looked first: for a
  -- Vitest project often Jest, which found none and said nothing.
  for i, runner in ipairs({ "jest", "vitest" }) do
    adapters[i].root = function(dir) return package_of(runner, dir) end
  end
  name_tests(adapters[2])
  for_debugging(adapters[1], { "--testTimeout=86400000" })
  for_debugging(adapters[2], { "--testTimeout=0", "--hookTimeout=0" })
  return adapters
end

return M
