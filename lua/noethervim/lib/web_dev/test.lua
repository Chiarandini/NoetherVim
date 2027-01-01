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

--- The project whose tests `runner` runs, for neotest: of a workspace, the
--- whole. neotest keeps a list of tests, with their results, for each answer,
--- and with one per package the same test was in several.
---@param runner "jest"|"vitest"
---@param dir string
---@return string? root
function M.root(runner, dir)
  local web = require("noethervim.language.web")
  local top = web.top(dir)
  if not top then return nil end
  if package_of(runner, dir) then return top end
  -- The top of a workspace need not have the runner its packages have.
  if web.root(dir) ~= top then return nil end
  for _, package in ipairs(web.packages(top)) do
    if package_of(runner, package) then return top end
  end
  return nil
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

--- A title as a pattern: `test.each` fills in "%i of $name". Even for "%%"
--- anything goes: Vitest 5 makes "0% 0" of a "%i%%".
---@param title string
---@param quote fun(text: string): string
---@param any string
---@return string pattern, boolean filled  whether anything is filled in
local function pattern_of(title, quote, any)
  local out, at, filled = {}, 1, false
  while true do
    local from, to = title:find("%%[psdifjoOc#%$%%]", at)
    local name, name_end = title:find("%$[%w_#][%w_%.]*", at)
    if name and (not from or name < from) then from, to = name, name_end end
    if not from then break end
    out[#out + 1] = quote(title:sub(at, from - 1))
    out[#out + 1] = any
    filled, at = true, to + 1
  end
  return table.concat(out) .. quote(title:sub(at)), filled
end

--- The name of a test, or of a group of them, as Vitest's regular
--- expression. Vitest 5 joins the names of the groups with " > " where the
--- versions before had a space, and the plugin writes the space: one test
--- run alone was then skipped.
---@param tree table neotest's, at the test or the group
---@return string?
function M.vitest_pattern(tree)
  local node, names = tree, {}
  local function quote(text) return (text:gsub("[%^%$%(%)%[%]%{%}%.%*%+%-%?%/%|\\]", "\\%0"):gsub(" ", "\\s")) end
  while node and node:data().type ~= "file" and node:data().type ~= "dir" do
    table.insert(names, 1, (pattern_of(node:data().name, quote, ".*")))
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

--- The results of a run, with those of a `test.each` under the test in the
--- file. The runner names every case, and the plugins look for the name as it
--- is written: a test.each that passes was shown as failed.
---@param tree table neotest's, what was run
---@param results table<string, table>  the plugin's, by id; changed in place
---@param cases { id: string, status: string, message?: string }[]  every case the runner had, in its order
---@return table<string, table>
function M.gather(tree, results, cases)
  local tests = {}
  for _, pos in tree:iter() do
    if pos.type == "test" then tests[pos.id] = pos end
  end
  for id, pos in pairs(tests) do
    local pattern, filled = pattern_of(id:sub(#pos.path + 1), vim.pesc, ".-")
    local mine = vim.tbl_filter(function(case)
      if case.id == id then return true end
      return filled and not tests[case.id] and case.id:sub(1, #pos.path) == pos.path
        and case.id:sub(#pos.path + 1):find("^" .. pattern .. "$") ~= nil
    end, cases)
    if #mine > 1 or (mine[1] and mine[1].id ~= id) then
      local all, short = { status = "skipped", errors = {} }, {} ---@type table, string[]
      for _, case in ipairs(mine) do
        local one = results[case.id] or {}
        all.output = all.output or one.output
        short[#short + 1] = one.short
        if case.status == "failed" then
          all.status = "failed"
          local name = case.id:match("::([^\n]*)$"):gsub("^.*::", "")
          local errors = one.status == "failed" and one.errors or { { message = case.message or "" } }
          for _, err in ipairs(errors) do
            all.errors[#all.errors + 1] = vim.tbl_extend("force", err, { message = name .. ":\n" .. err.message })
          end
        elseif case.status == "passed" and all.status ~= "failed" then
          all.status = "passed"
        end
      end
      all.short = table.concat(short, "\n")
      for _, case in ipairs(mine) do results[case.id] = nil end
      results[id] = all
    end
  end
  return results
end

---@param adapter table
local function gathered(adapter)
  local stock = adapter.results
  adapter.results = function(spec, result, tree)
    local results = stock(spec, result, tree)
    local ok, data = pcall(function()
      return vim.json.decode(require("neotest.lib").files.read(spec.context.results_path), { luanil = { object = true } })
    end)
    local cases = {}
    for _, file in ipairs(ok and data.testResults or {}) do
      for _, case in ipairs(file.assertionResults or {}) do
        local names = vim.tbl_filter(function(name) return name ~= "" end, case.ancestorTitles or {})
        cases[#cases + 1] = { id = table.concat(vim.list_extend(vim.list_extend({ file.name }, names), { case.title }), "::"),
          status = case.status, message = (case.failureMessages or {})[1] }
      end
    end
    return M.gather(tree, results, cases)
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
  local web = require("noethervim.language.web")
  local adapters = { require("neotest-jest")({ cwd = web.root }), require("neotest-vitest")({ cwd = web.vitest_dir,
    -- The plugin looks in the nearest node_modules only. In a workspace that
    -- is the cache Vitest itself leaves in the package, and every run after
    -- the first failed: the command is at the top.
    vitestCommand = function(path) return require("noethervim.project").node_bin(path, "vitest") or "vitest" end }) }
  adapters[1].is_test_file, adapters[2].is_test_file = is_test_file("jest"), is_test_file("vitest")
  -- Each claims only a package it runs. The plugins claim any package, and
  -- "all the tests here" then went to whichever had looked first: for a
  -- Vitest project often Jest, which found none and said nothing.
  for i, runner in ipairs({ "jest", "vitest" }) do
    adapters[i].root = function(dir) return M.root(runner, dir) end
  end
  name_tests(adapters[2])
  gathered(adapters[1])
  gathered(adapters[2])
  for_debugging(adapters[1], { "--testTimeout=86400000" })
  for_debugging(adapters[2], { "--testTimeout=0", "--hookTimeout=0" })
  return adapters
end

return M
