--- Ways to a test: a picker of the project's, and the key between a file and
--- the tests of it.

local M = {}

local util = require("noethervim.util")

---@param text string
---@param level? integer
local function say(text, level)
  vim.notify(util.shown(text), level or vim.log.levels.INFO, { title = "Tests" })
end

-- ── The picker ───────────────────────────────────────────────────────

local ICON = { failed = { "✗ ", "DiagnosticError" }, passed = { "✓ ", "DiagnosticOk" },
  skipped = { "- ", "DiagnosticWarn" } }

--- The tests below `dir`, the failed ones first.
---@async
---@param client table  neotest.Client
---@param dir string
---@param file string  an adapter is found by a file as well as by its directory
---@return table[] items
function M.tests(client, dir, file)
  -- Asked for, so that a project neotest has not read yet is read now.
  client:get_position(dir, {})
  client:get_position(file, {})
  local items, seen = {}, {} ---@type table[], table<string, table>
  for _, adapter in ipairs(client:get_adapters()) do
    local results = client:get_results(adapter)
    for _, node in client:get_position(nil, { adapter = adapter }):iter_nodes() do
      local pos = node:data()
      local status = (results[pos.id] or {}).status
      if seen[pos.id] then
        -- A project inside a project: the result is with the one that ran it.
        seen[pos.id].status = seen[pos.id].status or status
      elseif pos.type == "test" and pos.range and vim.startswith(pos.path, dir .. "/") then
        local above, parent = {}, node:parent()
        while parent and (parent:data().type == "namespace" or parent:data().type == "test") do
          table.insert(above, 1, parent:data().name)
          parent = parent:parent()
        end
        above[#above + 1] = pos.name
        local name, short = table.concat(above, " > "), pos.path:sub(#dir + 2)
        items[#items + 1] = { id = pos.id, name = name, short = short, status = status, text = name .. " " .. short,
          file = pos.path, pos = { pos.range[1] + 1, pos.range[2] } }
        seen[pos.id] = items[#items]
      end
    end
  end
  table.sort(items, function(a, b)
    if (a.status == "failed") ~= (b.status == "failed") then return a.status == "failed" end
    if a.file ~= b.file then return a.file < b.file end
    return a.pos[1] < b.pos[1]
  end)
  return items
end

---@param client table  neotest.Client
local function pick(client)
  local file = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
  local dir = require("noethervim.language").top(file, vim.bo.filetype) or vim.fs.normalize(vim.uv.cwd() or ".")
  require("nio").run(function()
    local items = M.tests(client, dir, file)
    vim.schedule(function()
      local why = #items == 0 and require("noethervim.language").ready("test")
      if why then return say(why, vim.log.levels.WARN) end
      if #items == 0 then return say("No tests found in this project. Press `<Leader>tg` to begin one.") end
      Snacks.picker({
        title = "Tests",
        items = items,
        -- Without what is typed to reorder them, the failed ones stay on top.
        sort = { fields = { "score:desc", "idx" } },
        format = function(item)
          local icon = ICON[item.status] or { "  ", "Comment" }
          return { icon, { item.name }, { "  " .. item.short, "Comment" } }
        end,
        actions = { test_run = function(picker, item)
          picker:close()
          if item then require("neotest").run.run(item.id) end
        end },
        win = { input = { keys = { ["<C-r>"] = { "test_run", mode = { "n", "i" }, desc = "run it", nowait = true } } },
          list = { keys = { ["<C-r>"] = { "test_run", desc = "run it", nowait = true } } } },
      })
    end)
  end, function(ok, err)
    if not ok then vim.schedule(function() say("The tests could not be read: " .. tostring(err), vim.log.levels.WARN) end) end
  end)
end

---@param client table  neotest.Client
function M.pick(client)
  local ctx = require("noethervim.run.plan").context(0)
  if not ctx then return pick(client) end
  require("noethervim.language").tests(ctx, function(plan)
    if not plan or plan.error or plan.each then return pick(client) end
    say(require("noethervim.lib.shared.tests").only_all(plan))
  end, true)
end

-- ── Between a file and its tests ─────────────────────────────────────

local came_from = {} ---@type table<string, string>  a test file, and the code one came from
local was_at = {} ---@type table<integer, integer>  in a file with its own tests, the line of the code

--- Where the tests inside the file begin (Rust's `mod tests`).
---@param lang noethervim.Language
---@return integer?
local function inside(lang)
  if not lang.tests_inside then return nil end
  for i, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(lang.tests_inside) then return i end
  end
end

function M.go()
  local ctx, err = require("noethervim.run.plan").context(0)
  if not ctx then return say(err --[[@as string]], vim.log.levels.WARN) end
  local lang = require("noethervim.language").described(ctx.ft)
  if not lang then return say("NoetherVim does not know where the tests of this language are.") end
  local function edit(path) vim.cmd.edit(vim.fn.fnameescape(path)) end

  local code = lang.code_file and lang.code_file(ctx)
  local is_test = code ~= nil
  local back = came_from[ctx.path] or code or nil
  if is_test then
    if back and vim.uv.fs_stat(back) then return edit(back) end
    return say("The code these tests are for was not found.")
  end

  local at, buf, line = inside(lang), vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1]
  if at then
    vim.cmd("normal! m'")
    if line < at then
      was_at[buf] = line
      return vim.api.nvim_win_set_cursor(0, { at, 0 })
    end
    return vim.api.nvim_win_set_cursor(0, { math.min(was_at[buf] or 1, at), 0 })
  end

  local file = lang.test_file and lang.test_file(ctx)
  if not file then return say("No tests were found for this file.") end
  if file.path ~= ctx.path and vim.uv.fs_stat(file.path) then
    came_from[vim.fs.normalize(file.path)] = ctx.path
    return edit(file.path)
  end
  if not file.lines then return say("No tests were found for this file.") end
  local here = file.path == ctx.path
  vim.ui.select({ here and "Write a test at the end of this file" or "Write a test in " .. vim.fs.basename(file.path), "Not now" },
    { prompt = "This file has no tests yet" }, function(_, i)
      if i ~= 1 then return end
      came_from[vim.fs.normalize(file.path)] = not here and ctx.path or nil
      require("noethervim.inspect.language").open_file(file)
    end)
end

return M
