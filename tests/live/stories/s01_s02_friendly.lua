-- S01: add friendly-snippets: in markdown, h1<Tab> gives "# ", and h1 is in
-- the menu. S02: your b against friendly's: b<Tab> gives your "****", the
-- menu lists one b, yours, and friendly's row reads shadowed.
--
-- Markdown is a writing filetype, where the menu does not open as you
-- type (NoetherVim's conservative profile): <C-Space> opens it, as a reader
-- would.
return function(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "<Esc>")
  D.keys(h, "ih1")
  D.blink_ready(h)
  D.keys(h, "<C-Space>")
  local menu = D.wait(h, function()
    local m = D.lua(h, "return require('live_probe').menu()")
    return #m > 0 and m
  end, "the menu")
  D.ok("S01: h1 is in the menu", vim.tbl_contains(menu, "h1"), vim.inspect(menu))
  -- <Tab> and <Esc> apart: blink runs the expansion from vim.schedule, so
  -- an <Esc> already in the typeahead would leave insert mode under it.
  D.keys(h, "<Tab>")
  D.eq("S01: h1<Tab> gives '# '", D.lua(h, "return require('live_probe').line()"), "# ")
  D.keys(h, "<Esc>")

  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "ib")
  D.keys(h, "<C-Space>")
  menu = D.wait(h, function()
    local m = D.lua(h, "return require('live_probe').menu()")
    return #m > 0 and m
  end, "the menu for b")
  local bs = vim.tbl_filter(function(l) return l == "b" end, menu)
  D.eq("S02: the menu lists one b", #bs, 1)
  D.keys(h, "<Tab>")
  D.eq("S02: b<Tab> gives yours", D.lua(h, "return require('live_probe').line()"), "****")
  D.keys(h, "<Esc>")
  -- friendly's b is one entry with two prefixes, bold and b: its row stays
  -- on while bold is offered, and names b as shadowed (§10.2).
  local row = D.lua(h, [[
    for _, r in ipairs(require("snipdex").snippets({ win = 0 })) do
      if r.collection == "friendly-snippets" and vim.tbl_contains(r.triggers, "b") then
        return { state = r.state, aliases = vim.tbl_map(function(a) return a.trigger .. "<" .. a.by.collection end,
          r.shadowed_aliases or {}) }
      end
    end]])
  D.eq("S02: friendly's bold/b is on, its b shadowed by yours", row, { state = "on", aliases = { "b<@user" } })
  D.stop(h)
end
