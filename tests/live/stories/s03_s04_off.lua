-- S03: <C-x> on friendly's h1: not in the menu, no Tab expansion; one new
-- record; still off after a restart; a second instance drops it after
-- FocusGained. S04: off on friendly's bold/b entry (your b removed, and
-- fx-vscode's greedy b with it): neither alias expands or is listed;
-- survives a restart.
local function s03(D)
  D.make_config({})
  local a = D.start({ file = D.root .. "/a.md" })
  local b = D.start({ file = D.root .. "/b.md" })
  -- B has used markdown snippets before A switches h1 off.
  D.ok("S03: B lists h1 before", vim.tbl_contains(D.menu(b, "h"), "h1"))
  D.keys(b, "<Esc>")

  D.picker(a)
  D.row(a, "h1", "friendly-snippets", "markdown")
  D.keys(a, "<C-x>")
  local line = D.probe(a, "picker_current_line") or ""
  D.ok("S03: the row reads off, you", line:match("^off%s+you%s") ~= nil, line)
  D.close(a)
  local recs = D.probe(a, "records")
  D.eq("S03: one new record", recs and #recs, 1)
  D.eq("S03: it names friendly's h1, off", recs and recs[1] and { recs[1].collection, recs[1].name, recs[1].state },
    { "friendly-snippets", "header 1", "off" })

  local menu = D.menu(a, "h")
  D.ok("S03: the menu lists h2 but not h1", vim.tbl_contains(menu, "h2") and not vim.tbl_contains(menu, "h1"), vim.inspect(menu))
  D.keys(a, "<Esc>")
  D.ok("S03: h1<Tab> does not expand", not D.expand(a, "h1"):match("^#"))

  -- B: the file changed under it; focus brings it in.
  D.lua(b, "vim.api.nvim_exec_autocmds('FocusGained', {})")
  menu = D.menu(b, "h")
  D.ok("S03: B drops h1 after FocusGained", vim.tbl_contains(menu, "h2") and not vim.tbl_contains(menu, "h1"), vim.inspect(menu))
  D.keys(b, "<Esc>")
  D.ok("S03: and B does not expand it", not D.expand(b, "h1"):match("^#"))
  D.stop(b)

  a = D.restart(a, { file = D.root .. "/a.md" })
  menu = D.menu(a, "h")
  D.ok("S03: after a restart, still not listed", vim.tbl_contains(menu, "h2") and not vim.tbl_contains(menu, "h1"), vim.inspect(menu))
  D.keys(a, "<Esc>")
  D.ok("S03: after a restart, still off on Tab", not D.expand(a, "h1"):match("^#"))
  D.stop(a)
end

local function s04(D)
  D.root = D.root .. "-s04"
  D.make_config({ without = { "fx-vscode" }, user_files = { ["markdown.lua"] = {
    'local ls = require("luasnip")', "return {}" } } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("S04: before, b<Tab> gives friendly's bold", D.expand(h, "b"), "**** ")
  D.picker(h)
  D.row(h, "b", "friendly-snippets", "markdown")
  D.keys(h, "<C-x>")
  D.close(h)
  local recs = D.probe(h, "records")
  D.eq("S04: one record, on the entry", recs and recs[1] and { #recs, recs[1].name, recs[1].state },
    { 1, "Insert bold text", "off" })
  local function check(when)
    D.ok("S04: b does not expand" .. when, not D.expand(h, "b"):match("%*%*"))
    D.ok("S04: bold does not expand" .. when, not D.expand(h, "bold"):match("%*%*"))
    local menu = D.menu(h, "b")
    D.ok("S04: neither alias is listed" .. when, vim.tbl_contains(menu, "bi")
      and not vim.tbl_contains(menu, "b") and not vim.tbl_contains(menu, "bold"), vim.inspect(menu))
    D.keys(h, "<Esc>")
  end
  check("")
  h = D.restart(h, { file = D.root .. "/a.md" })
  check(", after a restart")
  D.stop(h)
end

return function(D)
  local base = D.root
  s03(D)
  D.root = base
  s04(D)
end
