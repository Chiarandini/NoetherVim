-- One headless run for S30 (tests/live/stories/s30_perf.lua): the first
-- InsertEnter in markdown and blink's snippet request, appended as a JSON
-- line to $LIVE_PERF_OUT. Quits without writing a session.
local out = {}
local function ms(t0) return (vim.uv.hrtime() - t0) / 1e6 end

-- Both what InsertEnter does before the next key (wall clock), and the
-- CPU it costs until things settle: a loader call schedules part of its
-- loading, so the first number alone would leave that out.
local c0, t0 = os.clock(), vim.uv.hrtime()
vim.api.nvim_feedkeys(vim.keycode("i<Esc>"), "tx", false)
out.first_insert_ms = ms(t0)
vim.wait(300)
out.first_insert_cpu_ms = (os.clock() - c0) * 1000

-- blink's snippet source, as the menu asks it (warm cache), and, where
-- NoetherVim has it, the transform that drops what snipdex does not show.
local ok_src, src = pcall(require, "blink.cmp.sources.snippets.luasnip")
if ok_src then
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "h" })
  vim.api.nvim_win_set_cursor(0, { 1, 1 })
  local s = src.new({})
  local ctx = { line = "h", cursor = { 1, 1 }, bufnr = vim.api.nvim_get_current_buf() }
  s:get_completions(ctx, function() end)
  local ok_host, host = pcall(require, "noethervim.snippets.host")
  local filter = ok_host and host.filter or function(items) return items end
  local times = {}
  for _ = 1, 15 do
    local t = vim.uv.hrtime()
    s:get_completions(ctx, function(r) out.blink_items = #filter(r.items) end)
    times[#times + 1] = ms(t)
  end
  table.sort(times)
  out.blink_request_ms = times[8]
end

local f = assert(io.open(vim.env.LIVE_PERF_OUT, "a"))
f:write(vim.json.encode(out) .. "\n")
f:close()
pcall(function() require("persistence").stop() end)
vim.g.minisessions_disable = true
vim.cmd("qa!")
