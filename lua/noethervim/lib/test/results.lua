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

--- The consumer, for neotest's `opts.consumers`.
---@param client table  neotest.Client
function M.consumer(client)
  client.listeners.results = function(adapter, results, partial)
    if partial then return end
    local failed, passed = count(client, adapter, results)
    if #failed + passed == 0 then return end
    local text
    if #failed == 0 then
      text = passed == 1 and "The test passed." or ("All %d tests passed."):format(passed)
    else
      local names = table.concat(failed, ", ", 1, math.min(3, #failed)) .. (#failed > 3 and ", ..." or "")
      text = ("%d failed, %d passed: %s. `%s` on a failed test shows why."):format(#failed, passed, names,
        require("noethervim.util").shown("<Leader>to"))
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
    output = function()
      local path, row = vim.api.nvim_buf_get_name(0), vim.api.nvim_win_get_cursor(0)[1] - 1
      require("nio").run(function()
        local id = failed_at(path, row)
        vim.schedule(function()
          local ctx = not id and require("noethervim.run").context(0) or nil
          local lang = ctx and require("noethervim.language").get(ctx.ft)
          if ctx and lang and lang.plain_tests then
            return lang.plain_tests(ctx, function(plan)
              if not plan then return require("neotest").output.open({ enter = true }) end
              vim.notify(require("noethervim.util").shown("These tests are plain programs, run together: `<Leader>ta` shows what they print."),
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
