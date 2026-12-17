-- S09: fx-lua's third-party autosnippet: typing its trigger does nothing;
-- after switching it on, it expands. S38: from a markdown buffer, the
-- collections view: fx-vscode reads `on` (three-state); <C-a> makes it
-- `on+auto` and its autosnippet fires in markdown; friendly's row (no
-- autosnippets) shows plain on/off. S67: installing fx-vscode (it has an
-- autosnippet): one notice names it as held back and points to <A-c>.

local function typed(D, h, text, unmapped)
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "<Esc>")
  D.keys(h, "i" .. text)
  if unmapped then
    D.lua(h, "vim.api.nvim_feedkeys(..., 'nt', false)", { unmapped })
  end
  D.settle(h, 300)
  local line = D.probe(h, "line")
  D.keys(h, "<Esc>")
  return line
end

local function s09_s38(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("S09: ;fxa does nothing while held", typed(D, h, ";fxa"), ";fxa")
  D.eq("S38: fx-> does nothing while held", typed(D, h, "fx-", ">"), "fx->")

  D.collections(h)
  local function value(id) return ((D.coll_line(h, id) or ""):match("^(%S+)")) end
  local function reason(id) return ((D.coll_line(h, id) or ""):match("^%S+%s+(%S+)")) end
  D.eq("S38: fx-vscode reads on", value("fx-vscode"), "on")
  D.eq("S38: its reason says held", reason("fx-vscode"), "held")
  D.eq("S38: friendly reads plain on", value("friendly-snippets"), "on")
  D.eq("S38: with no held reason", reason("friendly-snippets"), "friendly-snippets")
  D.coll(h, "fx-vscode")
  D.keys(h, "<C-a>")
  D.wait(h, function() return value("fx-vscode") == "on+auto" end, "fx-vscode on+auto")
  D.coll(h, "fx-lua")
  D.keys(h, "<C-a>")
  D.wait(h, function() return value("fx-lua") == "on+auto" end, "fx-lua on+auto")
  D.close(h)
  -- In markdown nvim-ts-autotag maps `>` (to close HTML tags), and a key
  -- typed through a mapping never reaches InsertCharPre, where LuaSnip
  -- expands autosnippets: no autosnippet ending in `>` can fire there.
  -- That is NoetherVim's plugin set, not the gate, so `>` goes in unmapped.
  D.eq("S38: fx-vscode's autosnippet fires", typed(D, h, "fx-", ">"), "→")
  D.eq("S09: fx-lua's autosnippet fires", typed(D, h, ";fxa"), "auto")
  local recs = D.probe(h, "records") or {}
  D.eq("S38: two gate records, without ft", vim.tbl_map(function(r) return { r.collection, r.kind, r.state, r.ft or "-" } end, recs),
    { { "fx-lua", "auto", "on", "-" }, { "fx-vscode", "auto", "on", "-" } })
  h = D.restart(h, { file = D.root .. "/a.md" })
  D.eq("S09: after a restart it still fires", typed(D, h, ";fxa"), "auto")
  D.stop(h)
end

local function s67(D)
  D.make_config({ without = { "fx-vscode" } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i")
  local first = D.notice(h, "new_collection_off")
  local ids = vim.tbl_map(function(it) return it.id end, first[1].items)
  D.ok("S67: before, fx-vscode is not named", not vim.tbl_contains(ids, "fx-vscode"), vim.inspect(ids))
  h = D.restart(h, { file = D.root .. "/a.md" })
  D.keys(h, "i")
  D.settle(h, 1500)
  D.eq("S67: nothing new, nothing said", #D.probe(h, "kinds", "new_collection_off"), 0)
  D.stop(h)

  D.write_plugins({})
  h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i")
  local n = D.notice(h, "new_collection_off")
  D.settle(h, 1000)
  n = D.probe(h, "kinds", "new_collection_off")
  D.eq("S67: one notice", #n, 1)
  D.eq("S67: it names fx-vscode alone, autosnippets held",
    vim.tbl_map(function(it) return { it.id, it.autosnippets_held } end, n[1].items), { { "fx-vscode", true } })
  local msg = table.concat(D.probe(h, "last_messages", 5), "\n")
  -- On a config with the latex bundle, tex is curated and fx-vscode is
  -- off there too: "fx-vscode: off in tex; autosnippets held back".
  D.ok("S67: the message names it and <A-c>", msg:match("fx%-vscode: [^\n]*autosnippets held back") ~= nil
    and msg:find("<A-c>", 1, true), msg)
  h = D.restart(h, { file = D.root .. "/a.md" })
  D.keys(h, "i")
  D.settle(h, 1500)
  D.eq("S67: not repeated after a restart", #D.probe(h, "kinds", "new_collection_off"), 0)
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s09"
  s09_s38(D)
  D.root = base .. "-s67"
  s67(D)
end
