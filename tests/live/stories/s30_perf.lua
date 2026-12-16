-- S30 (L5): §21.7's budgets, median of 15 runs, against a baseline that
-- is the commit before snipdex (f68c7f9) with this commit's statusline,
-- which no longer loads LuaSnip on its first redraw: so what differs is
-- snipdex and nothing else. Set LIVE_BASELINE to that tree (git archive
-- f68c7f9, then this checkout's lua/noethervim/lib/statusline/ copied
-- over it). The baseline config loads the same collections through the
-- loader calls a user without snipdex writes. Runs only with LIVE_PERF=1.
--   startup: at most 1 ms over the baseline, friendly-snippets installed
--   first InsertEnter in markdown with friendly: at most 10 ms over, in CPU
--   time until it settles (the loader calls schedule part of their work)
--   blink's snippet request: at most 1 ms slower
--   opening the picker with friendly's and NoetherVim-tex's filetypes
--   loaded: under 150 ms

local RUNS = 15

local function median(xs)
  table.sort(xs)
  return xs[math.ceil(#xs / 2)]
end

--- What a user without snipdex writes to have the same collections: the
--- loader calls, run when LuaSnip loads (as NoetherVim's own loads are),
--- so the baseline's first InsertEnter loads what snipdex's does.
local function loader_calls(D)
  local fx = D.snipdex .. "/tests/fixtures"
  return ([[{ "rafamadriz/friendly-snippets", init = function()
    vim.api.nvim_create_autocmd("User", { pattern = "LazyLoad", callback = function(ev)
      if ev.data ~= "LuaSnip" then return end
      require("luasnip.loaders.from_vscode").lazy_load()
      require("luasnip.loaders.from_lua").lazy_load({ paths = { %q, %q, %q } })
      return true
    end })
  end }]]):format(fx .. "/fx-lua/luasnippets", fx .. "/fx-manifest/main", fx .. "/fx-manifest/extra")
end

local function headless(D, tree, baseline)
  local saved = D.nv
  D.nv = tree
  D.make_config({ extra_specs = baseline and { loader_calls(D) } or nil })
  D.nv = saved
  local work = D.root .. "/perf"
  vim.fn.mkdir(work, "p")
  D.write(work .. "/t.md", { "# title", "", "some words here" })
  local out = work .. "/results.jsonl"
  os.remove(out)
  local starts = {}
  for i = 1, RUNS do
    local log = ("%s/st.%d.log"):format(work, i)
    D.sh({ D.nvim, "--headless", "--cmd", "let g:noethervim_auto_install = v:false", "--startuptime", log,
      -- Scheduled: --startuptime's "NVIM STARTED" is written before the
      -- event loop runs it, so startup does not count the probe's work.
      "-c", ("lua vim.schedule(function() dofile(%q) end)"):format(D.repo .. "/tests/live/perf_probe.lua"), work .. "/t.md" },
      { env = D.environ({ LIVE_PERF_OUT = out }), clear_env = true, cwd = work, timeout = 60000 })
    for line in io.lines(log) do
      if line:find("NVIM STARTED", 1, true) then starts[#starts + 1] = tonumber(line:match("^(%S+)")) end
    end
  end
  local rows = {}
  for line in io.lines(out) do rows[#rows + 1] = vim.json.decode(line) end
  local function col(k) return median(vim.tbl_map(function(r) return r[k] end, rows)) end
  return { startup = median(starts), insert = col("first_insert_ms"), insert_cpu = col("first_insert_cpu_ms"),
    blink = col("blink_request_ms"),
    items = rows[1] and rows[1].blink_items, runs = #rows }
end

local function picker(D)
  D.make_config({ bundles = { "languages.latex" }, extra_specs = {
    ('{ "Chiarandini/NoetherVim-tex", dir = %q }'):format(D.tex) } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  D.keys(h, ":e " .. D.root .. "/a.tex<CR>")
  D.keys(h, "i<Esc>")
  D.settle(h, 2000)
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  local times = {}
  for _ = 1, RUNS do
    times[#times + 1] = D.lua(h, [[
      local t0 = vim.uv.hrtime()
      require("noethervim.inspect").snippets()
      local picker
      vim.wait(2000, function()
        picker = require("snacks").picker.get()[1]
        return picker and #picker:items() > 0
      end, 1)
      local ms = (vim.uv.hrtime() - t0) / 1e6
      if picker then picker:close() end
      return ms]])
    D.settle(h, 100)
  end
  local fts = D.lua(h, [[
    local out = {}
    for ft in pairs(require("luasnip").get_snippets(nil, { type = "snippets" })) do out[#out + 1] = ft end
    table.sort(out)
    return table.concat(out, ",")]])
  D.stop(h)
  return median(times), fts
end

return function(D)
  if vim.env.LIVE_PERF ~= "1" then return D.skip("L5: LIVE_PERF=1 runs it") end
  local base_tree = vim.env.LIVE_BASELINE
  D.ok("S30: LIVE_BASELINE names the baseline tree", base_tree and vim.uv.fs_stat(base_tree .. "/lua/noethervim"), base_tree)
  if not base_tree then return end
  local root = D.root
  D.root = root .. "-base"
  local base = headless(D, base_tree, true)
  D.root = root .. "-now"
  local now = headless(D, D.repo)
  D.root = root .. "-picker"
  local pick, fts = picker(D)
  local report = {
    ("  %-26s %10s %10s %10s"):format("median of " .. RUNS, "baseline", "now", "budget"),
    ("  %-26s %10.2f %10.2f %10s"):format("startup ms", base.startup, now.startup, "+1"),
    ("  %-26s %10.2f %10.2f %10s"):format("first InsertEnter CPU ms", base.insert_cpu, now.insert_cpu, "+10"),
    ("  %-26s %10.2f %10.2f %10s"):format("  of which before next key", base.insert, now.insert, ""),
    ("  %-26s %10.3f %10.3f %10s"):format("blink request ms", base.blink, now.blink, "+1"),
    ("  %-26s %10s %10.2f %10s"):format("picker open ms", "-", pick, "150"),
    ("  blink items %s -> %s; picker over %s"):format(tostring(base.items), tostring(now.items), fts),
  }
  io.stdout:write(table.concat(report, "\n") .. "\n")
  D.ok("S30: startup within 1 ms of the baseline", now.startup <= base.startup + 1, report[2])
  D.ok("S30: first InsertEnter within 10 ms", now.insert_cpu <= base.insert_cpu + 10, report[3])
  D.ok("S30: blink's request within 1 ms", now.blink <= base.blink + 1, report[5])
  D.ok("S30: the picker opens under 150 ms", pick < 150, report[6])
end
