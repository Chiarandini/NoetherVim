-- S31: a copy whose origin plugin is removed: only its file,
-- LuaSnip/<ft>/<slug>.lua, fails to load; your other snippets and the
-- other plugins' work; health names the file.
--
-- The origin is a plugin written here, fx-helper, whose snippet calls a
-- helper module of its own: a Lua copy carries the locals it uses
-- (§12.1), so the copy requires fx_helper, which is gone with the plugin.

local function plugin(D)
  local dir = D.root .. "/fx-helper"
  D.write(dir .. "/lua/fx_helper/init.lua", { "return { text = function() return 'helped' end }" })
  D.write(dir .. "/luasnippets/markdown.lua", {
    'local ls = require("luasnip")',
    'local helper = require("fx_helper")',
    "return {",
    '  ls.snippet({ trig = "fxhelp", name = "helped" }, { ls.text_node(helper.text()) }),',
    "}",
  })
  return ('{ "fx-helper", dir = %q, name = "fx-helper" }'):format(dir)
end

return function(D)
  local spec = plugin(D)
  D.make_config({ extra_specs = { spec } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("before: fxhelp is the plugin's", D.expand(h, "fxhelp"), "helped")
  D.picker(h)
  D.row(h, "fxhelp", "fx-helper", "markdown")
  D.keys(h, "<C-e>")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/markdown/fx%-helper%.lua$") end, "the copy")
  local text = table.concat(D.probe(h, "lines"), "\n")
  D.ok("S31: the copy carries the helper's require", text:find('require("fx_helper")', 1, true) ~= nil, text)
  D.keys(h, ":%s/helper.text()/helper.text() .. '!'/<CR>")
  D.keys(h, ":w<CR>")
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.wait(h, function() return D.expand(h, "fxhelp") == "helped!" end, "the copy to expand")
  D.stop(h)

  -- The plugin is removed from your plugins.
  D.write_plugins({})
  h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  local n = D.notice(h, "refused")
  D.settle(h, 800)
  local errs = vim.tbl_filter(function(x) return x.reason == "load_error" end, D.probe(h, "kinds", "refused"))
  D.eq("S31: one file fails to load", #errs, 1)
  D.ok("S31: the copy's file", (errs[1] and errs[1].path or ""):find("LuaSnip/markdown/fx%-helper%.lua$") ~= nil, vim.inspect(errs))
  D.eq("S31: your other snippets work", D.expand(h, "b"), "****")
  D.eq("S31: and the other plugins'", D.expand(h, "h1"), "# ")
  D.ok("S31: fxhelp is gone", D.expand(h, "fxhelp") ~= "helped!")
  D.keys(h, ":checkhealth noethervim<CR>")
  D.wait(h, function()
    return table.concat(D.probe(h, "lines"), "\n"):find("fx-helper.lua cannot load", 1, true) ~= nil
  end, "health to name the file", 30000)
  D.ok("S31: health names it", true)
  D.stop(h)
end
