-- S80: the snippet picker lists every filetype loaded this session, the
-- rows that apply in this buffer (its filetypes and `all`) first, and its
-- title says how many apply here and how many elsewhere. Rows of another
-- filetype loaded only because a buffer of it was open (lua here, and vim
-- with it) come after.

return function(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  -- A lua buffer loads lua's snippets (and vim's, with them); back in
  -- markdown, they stay loaded.
  D.lua(h, ("vim.cmd.edit(%q)"):format(D.root .. "/b.lua"))
  D.keys(h, "i<Esc>")
  D.lua(h, ("vim.cmd.edit(%q)"):format(D.root .. "/a.md"))
  D.keys(h, "i<Esc>")
  D.picker(h)

  local title = D.probe(h, "picker_title") or ""
  local here, elsewhere = title:match("^Snippets %(markdown%) · (%d+) here, (%d+) elsewhere$")
  D.ok("S80: the title counts the rows here and elsewhere", here ~= nil, title)

  local rows = D.probe(h, "picker_rows") or {}
  local n_here, n_else, first_else, late_here, wrong, lua = 0, 0, nil, false, {}, false
  for i, r in ipairs(rows) do
    if r.here then
      n_here = n_here + 1
      if first_else then late_here = true end
      if r.ft ~= "markdown" and r.ft ~= "all" then wrong[#wrong + 1] = r.ft end
    else
      n_else = n_else + 1
      first_else = first_else or i
      if r.ft == "lua" then lua = true end
    end
  end
  D.ok("S80: rows here are markdown's and all's", #wrong == 0, vim.inspect(wrong))
  D.ok("S80: every row here comes before every row elsewhere", n_here > 0 and not late_here,
    ("%d here, first elsewhere at %s"):format(n_here, tostring(first_else)))
  D.ok("S80: lua's rows are listed, elsewhere", lua)
  D.eq("S80: the title's counts are the rows'", { tonumber(here), tonumber(elsewhere) }, { n_here, n_else })
  D.close(h)
  D.stop(h)
end
