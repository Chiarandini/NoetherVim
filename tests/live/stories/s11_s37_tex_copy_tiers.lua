-- S11: <C-e> on a NoetherVim-tex snippet (href): a copy in
-- LuaSnip/tex/noethervim-tex.lua; after the save the original reads
-- `replaced`; editing the copy changes the expansion; restoring and saving
-- bring the original back.
-- S37: a runtime pack promoted with `tiers`, after a restart: on in tex
-- with its autosnippets; against NoetherVim-tex's snippet of the same
-- trigger, NoetherVim-tex's wins (priorities); with that one switched off,
-- the pack's expands. The pack is written here (fx-pack, shaped like
-- snipdex's fx-runtime, plus an `href` of its own).

local function at_body(D, h) D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })") end
local function href(D, h) return D.typed_after(h, "", "href<Tab>") end

local function row_state(D, h, trigger, collection)
  return D.lua(h, [[
    local trigger, collection = ...
    for _, r in ipairs(require("snipdex").snippets({ ft = "tex" })) do
      if r.collection == collection and vim.tbl_contains(r.triggers, trigger) then return r.state end
    end
    return vim.NIL]], { trigger, collection })
end

local function s11(D)
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex")
  local h = D.start({ file = tex })
  at_body(D, h)
  D.eq("S11: before, href is NoetherVim-tex's", href(D, h), "\\href{url}{display name}")
  D.picker(h)
  D.row(h, "href", "NoetherVim-tex", "tex")
  D.keys(h, "<C-e>")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/tex/noethervim%-tex%.lua$") end, "the copy")
  D.ok("S11: the copy is in LuaSnip/tex/noethervim-tex.lua", true)
  D.save(h)
  D.wait(h, function() return row_state(D, h, "href", "NoetherVim-tex") == "replaced" end, "the original to read replaced")
  D.ok("S11: after the save the original reads replaced", true)
  D.keys(h, ":%s/\\\\href{/\\\\hreff{/<CR>")
  D.save(h)
  D.keys(h, ":e " .. tex .. "<CR>")
  at_body(D, h)
  D.wait(h, function() return href(D, h) == "\\hreff{url}{display name}" end, "the edited copy to expand", 10000)
  D.ok("S11: editing the copy changes the expansion", true)
  D.picker(h)
  D.row(h, "href", "@user", "tex")
  D.keys(h, "<A-r>")
  D.wait(h, function() return D.lua(h, "return vim.bo.modified") end, "the copy taken out")
  D.save(h)
  D.keys(h, ":e " .. tex .. "<CR>")
  at_body(D, h)
  D.wait(h, function() return href(D, h) == "\\href{url}{display name}" end, "the original back", 10000)
  D.ok("S11: restore and save bring the original back", true)
  D.eq("S11: and it reads on again", row_state(D, h, "href", "NoetherVim-tex"), "on")
  D.stop(h)
end

local function pack(D)
  local dir = D.root .. "/fx-pack"
  D.write(dir .. "/lua/fx_pack/init.lua", {
    "local M = {}",
    "function M.setup()",
    '  local ls = require("luasnip")',
    "  local s, t = ls.snippet, ls.text_node",
    '  ls.add_snippets("tex", {',
    '    s({ trig = "fxpk", name = "pack one" }, { t("pack one") }),',
    '    s({ trig = "href", name = "pack href" }, { t("PACK HREF") }),',
    "  }, { default_priority = 0 })",
    '  ls.add_snippets("tex", { s({ trig = ";fxpk", name = "pack auto", wordTrig = false }, { t("pack auto") }) },',
    '    { type = "autosnippets", default_priority = 0 })',
    "end",
    "return M",
  })
  return ('{ "fx-pack", dir = %q, name = "fx-pack", ft = "tex", config = function() require("fx_pack").setup() end }'):format(dir)
end

local function s37(D)
  local spec = pack(D)
  D.make_config({ tex = true, extra_specs = { spec } })
  local tex = D.tex_file(D.root .. "/a.tex")
  local h = D.start({ file = tex })
  at_body(D, h)
  D.ok("S37: a plugin's pack, off in tex by default", D.typed_after(h, "", "fxpk<Tab>") ~= "pack one")
  D.stop(h)

  D.set_user_config('return { snippets = { tiers = { ["fx-pack"] = "curated" } } }')
  h = D.start({ file = tex })
  at_body(D, h)
  D.eq("S37: promoted, it is on in tex", D.typed_after(h, "", "fxpk<Tab>"), "pack one")
  D.eq("S37: with its autosnippets", D.typed_after(h, "x ", ";fxpk"), "x pack auto")
  D.eq("S37: NoetherVim-tex's href wins on priority", href(D, h), "\\href{url}{display name}")
  D.picker(h)
  D.row(h, "href", "NoetherVim-tex", "tex")
  D.keys(h, "<C-x>")
  D.close(h)
  D.eq("S37: with that one off, the pack's expands", href(D, h), "PACK HREF")
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s11"
  s11(D)
  D.root = base .. "-s37"
  s37(D)
end
