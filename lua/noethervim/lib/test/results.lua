--- What neotest does not say: that a run has ended and how, and which
--- subtest the failure of a test is in.

local M = {}

---@param client table  neotest.Client
---@param adapter string
---@param results table<string, table>
---@return string[] failed, integer passed  names of the failed tests, and how many passed
local function count(client, adapter, results)
  local failed, passed = {}, 0
  for id, result in pairs(results) do
    local tree = client:get_position(id, { adapter = adapter })
    local pos = tree and tree:data()
    -- A test with subtests says what they say.
    if pos and pos.type == "test" and #tree:children() == 0 then
      if result.status == "failed" then failed[#failed + 1] = pos.name end
      if result.status == "passed" then passed = passed + 1 end
    end
  end
  table.sort(failed)
  return failed, passed
end

--- Show in the statusline the tests that run, and how many have ended. An
--- adapter that tells nothing before the end has no number to show.
---@param client table  neotest.Client
---@return fun(adapter: string, results: table, partial: boolean) ended
local function progress(client)
  local running = {} ---@type table<string, { runs: integer, all: table<string, true>, ended: table<string, true> }>
  local done ---@type fun()?

  local function label()
    local dap = package.loaded.dap
    -- A test under the debugger says so in a place of its own.
    if dap and dap.session() then return nil end
    local all, ended = 0, 0
    for _, run in pairs(running) do all, ended = all + vim.tbl_count(run.all), ended + vim.tbl_count(run.ended) end
    return ended > 0 and ("testing %d/%d"):format(ended, all) or "testing"
  end

  client.listeners.run = function(adapter, _, ids)
    local tests = require("noethervim.lib.shared.tests")
    tests.round = tests.round + 1
    local run = running[adapter] or { runs = 0, all = {}, ended = {} }
    running[adapter] = run
    run.runs = run.runs + 1
    for _, id in ipairs(ids) do
      local tree = client:get_position(id, { adapter = adapter })
      if tree and tree:data().type == "test" and #tree:children() == 0 then run.all[id], run.ended[id] = true, nil end
    end
    done = done or require("noethervim.statusline.busy").start(label, function() require("neotest").summary.open() end)
  end

  return function(adapter, results, partial)
    local run = running[adapter]
    if not run then return end
    for id in pairs(results) do
      if run.all[id] then run.ended[id] = true end
    end
    if partial then return end
    run.runs = run.runs - 1
    if run.runs < 1 then running[adapter] = nil end
    if not next(running) and done then
      done()
      done = nil
    end
  end
end

--- The consumer, for neotest's `opts.consumers`.
---@param client table  neotest.Client
function M.consumer(client)
  local ended = progress(client)
  client.listeners.results = function(adapter, results, partial)
    ended(adapter, results, partial)
    if partial then return end
    local failed, passed = count(client, adapter, results)
    if #failed + passed == 0 then return end
    local text
    if #failed == 0 then
      text = passed == 1 and "The test passed." or ("All %d tests passed."):format(passed)
    else
      text = require("noethervim.util").shown(("%d failed, %d passed. Press `<SearchLeader>t` to find them, and "
        .. "`<Leader>to` on one to see why."):format(#failed, passed))
    end
    vim.schedule(function()
      vim.notify(text, #failed > 0 and vim.log.levels.WARN or vim.log.levels.INFO,
        { title = "Tests", id = "noethervim-tests" })
    end)
  end

  --- The output of the test at `row`, or of the subtest that failed in it.
  ---@async
  ---@param path string
  ---@param row integer  from 0
  ---@return string? id
  local function failed_at(path, row)
    local tree, adapter = client:get_nearest(path, row, {})
    if not tree then return nil end
    local results = client:get_results(adapter)
    for _, node in tree:iter_nodes() do
      local pos = node:data()
      if pos.type == "test" and #node:children() == 0 and results[pos.id] and results[pos.id].status == "failed" then
        return pos.id
      end
    end
  end

  return {
    find = function() require("noethervim.lib.test.find").pick(client) end,
    output = function()
      local path, row = vim.api.nvim_buf_get_name(0), vim.api.nvim_win_get_cursor(0)[1] - 1
      require("nio").run(function()
        local id = failed_at(path, row)
        vim.schedule(function()
          local ctx = not id and require("noethervim.run").context(0) or nil
          local lang = ctx and require("noethervim.language").get(ctx.ft)
          local own = ctx and lang and lang.tests_command and lang.tests_command(ctx)
          if own then
            return vim.notify(require("noethervim.util").shown(require("noethervim.lib.shared.tests").only_all(own)),
              vim.log.levels.INFO, { title = "Tests" })
          end
          if ctx and lang and lang.plain_tests then
            return lang.plain_tests(ctx, function(plan)
              if not plan then return require("neotest").output.open({ enter = true }) end
              vim.notify(require("noethervim.util").shown("These tests are plain programs. Press `<Leader>ta` to see what they print."),
                vim.log.levels.INFO, { title = "Tests" })
            end)
          end
          require("neotest").output.open({ enter = true, position_id = id })
          -- Where the building is in the output too, start at what failed.
          vim.defer_fn(function()
            if vim.bo.filetype ~= "neotest-output" then return end
            if vim.fn.search([[panicked at]], "w") > 0 then vim.cmd("normal! zt") end
          end, 150)
        end)
      end)
    end,
  }
end

return M
