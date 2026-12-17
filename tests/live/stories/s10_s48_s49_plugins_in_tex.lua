-- Plugins' snippets in tex, where NoetherVim's default switches them off
-- (its curated filetype, from NoetherVim-tex's manifest).
-- S10: friendly and fx-vscode in tex: no plugin item in the tex menu, the
-- `all` snippets (date) included; in markdown extended to tex, friendly's
-- tex snippets are absent; after <A-f> "on for tex" on both they appear,
-- and fx-vscode's autosnippet still does not fire.
-- S48: markdown extended to tex: NoetherVim-tex's snippets expand there and
-- friendly's tex snippets do not (D2); a copy in LuaSnip/tex/ replaces its
-- original in markdown too.
-- S49: installing a collection that serves tex: one notice naming <A-c>;
-- not repeated after a restart.

local function at_body(D, h) D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })") end

local function tab_after(D, h, prefix, trigger)
  return D.typed_after(h, prefix, trigger .. "<Tab>")
end

local function s10_s48(D)
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex")
  local h = D.start({ file = tex })
  at_body(D, h)
  local menu = D.menu(h, "hre", true)
  D.ok("S10: the tex menu works (NoetherVim-tex's href)", vim.tbl_contains(menu, "href"), vim.inspect(menu))
  D.keys(h, "<Esc>")
  menu = D.menu(h, "dat", true)
  D.ok("S10: friendly's date (an `all` snippet) is not in the tex menu", not vim.tbl_contains(menu, "date"), vim.inspect(menu))
  D.keys(h, "<Esc>")
  menu = D.menu(h, "fxd", true)
  D.ok("S10: nor fx-vscode's fxdate", not vim.tbl_contains(menu, "fxdate"), vim.inspect(menu))
  D.keys(h, "<Esc>")

  -- Markdown extended to tex, as a config might ask.
  D.lua(h, [[require("luasnip").filetype_extend("markdown", { "tex" })]])
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.eq("S48: NoetherVim-tex's href expands in markdown", D.expand(h, "href"), "\\href{url}{display name}")
  D.ok("S48/S10: friendly's tex item does not", not D.expand(h, "item"):find("\\item", 1, true))
  menu = D.menu(h, "ite")
  D.ok("S10: nor is it in markdown's menu", not vim.tbl_contains(menu, "item"), vim.inspect(menu))
  D.keys(h, "<Esc>")

  -- S48: a copy of href, in LuaSnip/tex/, changed.
  D.keys(h, ":e " .. tex .. "<CR>")
  at_body(D, h)
  D.picker(h)
  D.row(h, "href", "NoetherVim-tex", "tex")
  D.keys(h, "<C-e>")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/tex/noethervim%-tex%.lua$") end, "the copy")
  D.keys(h, ":%s/\\\\href{/\\\\hreff{/<CR>")
  D.save(h)
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.wait(h, function() return D.expand(h, "href") == "\\hreff{url}{display name}" end, "the copy in markdown", 10000)
  D.ok("S48: the copy replaces its original in markdown too", true)

  -- S10: on for tex, both plugins.
  D.keys(h, ":e " .. tex .. "<CR>")
  at_body(D, h)
  D.collections(h)
  for _, id in ipairs({ "friendly-snippets", "fx-vscode" }) do
    D.coll(h, id)
    D.keys(h, "<A-f>")
    D.choose(h, "tex")
    D.choose(h, "on")
  end
  D.close(h)
  menu = D.menu(h, "dat", true)
  D.ok("S10: after <A-f> on for tex, friendly's date is listed", vim.tbl_contains(menu, "date"), vim.inspect(menu))
  D.keys(h, "<Esc>")
  menu = D.menu(h, "fxd", true)
  D.ok("S10: and fx-vscode's fxdate", vim.tbl_contains(menu, "fxdate"), vim.inspect(menu))
  D.keys(h, "<Esc>")
  -- fx-vscode's autosnippet (markdown's fx->) stays held: "on" is not on+auto.
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "<Esc>")
  D.keys(h, "ifx-")
  D.lua(h, "vim.api.nvim_feedkeys('>', 'nt', false)")
  D.settle(h, 300)
  D.eq("S10: fx-vscode's autosnippet still does not fire", D.probe(h, "line"), "fx->")
  D.keys(h, "<Esc>")
  D.stop(h)
end

local function s49(D)
  D.make_config({ tex = true })
  local h = D.start({ file = D.root .. "/a.md" })
  D.settle(h, 1000)
  D.stop(h)
  D.write_plugins({ extra_specs = {
    ('{ "Chiarandini/NoetherVim-tex", dir = %q }'):format(D.tex),
    ('{ "fx-updatable", dir = %q, name = "fx-updatable" }'):format(D.snipdex .. "/tests/fixtures/fx-updatable/v1"),
  } })
  h = D.start({ file = D.root .. "/a.md" })
  local n = D.notice(h, "new_collection_off")
  D.settle(h, 800)
  n = D.probe(h, "kinds", "new_collection_off")
  D.eq("S49: one notice", #n, 1)
  D.eq("S49: naming fx-updatable, off in tex", n[1] and vim.tbl_map(function(it) return { it.id, it.off_in } end, n[1].items),
    { { "fx-updatable", { "tex" } } })
  local said = D.probe(h, "messages_with", "fx-updatable: off in tex")
  D.ok("S49: the message names it and <A-c>", #said == 1 and said[1].msg:find("<A-c>", 1, true), vim.inspect(said))
  h = D.restart(h, { file = D.root .. "/a.md" })
  D.settle(h, 1500)
  D.eq("S49: not repeated after a restart", #D.probe(h, "kinds", "new_collection_off"), 0)
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s10"
  s10_s48(D)
  D.root = base .. "-s49"
  s49(D)
end
