-- L4: :Lazy update of a real git plugin (fx-updatable, cloned from a bare
-- repository in the story's root), driven from the terminal.
-- S12: v1->v2 (body changed): one "out of date" notice; the copy reads
-- `expired`; its diff holds a line unique to each version; acknowledging
-- clears it.
-- S13: v2->v3 (trigger renamed): the copy reads `orphaned`, one notice, and
-- still expands; the renamed original is on, not rebound; <A-a> unlinks
-- the copy.
-- S32: v3->v4 (file removed), then that filetype opened for the first
-- time: its snippets gone, the record naming one orphaned, nothing raises.
-- S29: :Lazy update while editing: the changed snippet reloads without a
-- restart, in one reload pass.

local function row(D, h, trigger, collection)
  return D.lua(h, [[
    local trigger, collection = ...
    for _, r in ipairs(require("snipdex").snippets({ ft = "markdown" })) do
      if vim.tbl_contains(r.triggers, trigger) and r.collection == collection then
        return { state = r.state, reason = r.reason or "", copy = r.copy and r.copy.status or "none" }
      end
    end
    return vim.NIL]], { trigger, collection })
end

local function fresh(D)
  vim.fn.delete(D.updatable_dir(), "rf")
end

--- No error reached the reader: none in :messages, no hit-enter prompt.
local function quiet(D, h)
  local msgs = D.lua(h, "return vim.api.nvim_exec2('messages', { output = true }).output")
  return not msgs:find("E%d+:") and not msgs:find("rror") and D.lua(h, "return vim.fn.mode()") ~= "r", msgs
end

local function chain(D)
  fresh(D)
  local bare = D.updatable(1)
  D.make_config({ extra_specs = { D.updatable_spec(bare) } })
  D.install()
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("v1: fxup gives one", D.expand(h, "fxup"), "one")

  -- A copy at v1, saved.
  D.picker(h)
  D.row(h, "fxup", "fx-updatable", "markdown")
  D.keys(h, "<C-e>")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/markdown/fx%-updatable%.lua$") end, "the copy")
  D.save(h)
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  -- Saved unchanged, it reads identical.
  D.wait(h, function() local r = row(D, h, "fxup", "@user") return r ~= vim.NIL and r.copy == "identical" end, "the copy, linked")

  -- S12: v2.
  D.updatable(2)
  D.lazy_update(h, 2)
  local n = D.notice(h, "expired")
  D.settle(h, 1000)
  D.eq("S12: one out-of-date notice", #D.probe(h, "kinds", "expired"), 1)
  D.ok("S12: shown, naming <A-o>", #D.probe(h, "messages_with", "out of date") == 1)
  D.eq("S12: the copy reads expired", row(D, h, "fxup", "@user").copy, "expired")
  D.picker(h)
  D.row(h, "fxup", "@user", "markdown")
  D.ok("S12: its row says so", (D.probe(h, "picker_current_line") or ""):find("expired", 1, true) ~= nil,
    D.probe(h, "picker_current_line"))
  D.keys(h, "<A-d>")
  -- Two windows side by side; floats (a config's scrollbars, headers)
  -- do not count.
  local tiled = [[
    local out = {}
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_config(w).relative == "" then
        local b = vim.api.nvim_win_get_buf(w)
        out[vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":t")] = table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n")
      end
    end
    return out]]
  D.wait(h, function() return vim.tbl_count(D.lua(h, tiled)) == 2 end, "the diff tab")
  local sides = D.lua(h, tiled)
  D.ok("S12: the diff has your line", (sides["your copy"] or ""):find('"one"', 1, true) ~= nil, vim.inspect(sides))
  D.ok("S12: and the original's", (sides["the original now"] or ""):find('"two"', 1, true) ~= nil, vim.inspect(sides))
  D.keys(h, ":tabclose<CR>")
  D.picker(h)
  D.row(h, "fxup", "@user", "markdown")
  D.keys(h, "<A-a>")
  D.wait(h, function() return D.lua(h, "return vim.bo.modified") end, "the acknowledged copy")
  D.save(h)
  D.wait(h, function() local c = row(D, h, "fxup", "@user").copy return c ~= "expired" and c ~= "none" end, "the copy to be current")
  D.ok("S12: acknowledging clears it", true)
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.eq("S12: the copy still expands", D.expand(h, "fxup"), "one")

  -- S13: v3 renames fxup to fxup2.
  D.updatable(3)
  D.lazy_update(h, 3)
  D.notice(h, "orphaned")
  D.settle(h, 1000)
  local orphans = vim.tbl_filter(function(x) return x.copy ~= nil end, D.probe(h, "kinds", "orphaned"))
  D.eq("S13: one notice", #orphans, 1)
  D.eq("S13: the copy reads orphaned", row(D, h, "fxup", "@user").copy, "orphaned")
  D.eq("S13: and still expands", D.expand(h, "fxup"), "one")
  D.eq("S13: the renamed original expands", D.expand(h, "fxup2"), "two")
  local r2 = row(D, h, "fxup2", "fx-updatable")
  D.eq("S13: it reads on, not replaced", r2 ~= vim.NIL and r2.state, "on")
  D.picker(h)
  D.row(h, "fxup", "@user", "markdown")
  D.keys(h, "<A-a>")
  D.wait(h, function() return D.lua(h, "return vim.bo.modified") end, "the unlinked copy")
  D.save(h)
  D.wait(h, function() local r = row(D, h, "fxup", "@user") return r ~= vim.NIL and r.copy == "none" end, "the copy to be plain")
  D.ok("S13: <A-a> unlinks it", not table.concat(D.probe(h, "lines"), "\n"):find("replaces(", 1, true))
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")

  -- S32: a choice on fxup2, then v4 removes markdown.lua, opened afresh.
  D.picker(h)
  D.row(h, "fxup2", "fx-updatable", "markdown")
  D.keys(h, "<C-x>")
  D.close(h)
  D.eq("S32: one record", #(D.probe(h, "records") or {}), 1)
  h = D.restart(h, { file = D.root .. "/a.tex" })
  D.keys(h, "i<Esc>")
  D.updatable(4)
  D.lazy_update(h, 4)
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.ok("S32: fxup2 is gone", D.expand(h, "fxup2") ~= "two")
  D.wait(h, function()
    return D.lua(h, "return #require('snipdex').records().orphaned") == 1
  end, "the record to read orphaned")
  D.ok("S32: its record reads orphaned", true)
  local ok, msgs = quiet(D, h)
  D.ok("S32: nothing raised", ok, msgs)
  D.stop(h)
  fresh(D)
end

local function s29(D)
  fresh(D)
  local bare = D.updatable(1)
  D.make_config({ extra_specs = { D.updatable_spec(bare) } })
  D.install()
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("S29: v1 gives one", D.expand(h, "fxup"), "one")
  D.lua(h, [[
    local r = require("snipdex.reload")
    local pass = r.pass
    _G.__passes = 0
    r.pass = function(...) _G.__passes = _G.__passes + 1 return pass(...) end]])
  D.updatable(2)
  D.lazy_update(h, 2)
  D.wait(h, function() return D.expand(h, "fxup") == "two" end, "fxup to give two")
  D.ok("S29: reloaded without a restart", true)
  D.eq("S29: in one reload pass", D.lua(h, "return _G.__passes"), 1)
  D.stop(h)
  fresh(D)
end

return function(D)
  local base = D.root
  D.root = base .. "-chain"
  chain(D)
  D.root = base .. "-s29"
  s29(D)
end
