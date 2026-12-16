-- S45: NoetherVim-tex's goldens: every golden trigger, typed in a live
-- NoetherVim with the latex bundle (VimTeX deciding prose and maths), and
-- autopairs, blink and the rest of the keys in place, expands to what it
-- expanded to before snipdex.
--
-- The cases are snipdex's (tests/goldens/noethervim_tex_spec.lua), typed
-- with NoetherVim's keys: <Tab> expands, <C-q> cycles a choice. Their
-- expected outputs here are NoetherVim's own, recorded from the commit
-- before snipdex took over (LIVE_RECORD=1, NOETHERVIM_DIR on `git archive
-- 63a5db4^` unpacked, LIVE_NV_REV naming it): a minimal setup's outputs differ where autopairs or
-- NoetherVim's keys take part, and those are part of what must not change.

local prose = { lines = { "Hence " }, row = 1, col = 5 } -- cursor at end of "Hence "
local maths = { lines = { "$x $" }, row = 1, col = 2 }    -- cursor after "x" inside $…$
local start = { lines = { "" }, row = 1, col = 0 }        -- an empty line
local cases = {
  { "prose: wlog", prose, "a wlog " },
  { "prose: tfae", prose, "a tfae " },
  { "prose: iff", prose, "a iff " },
  { "prose: wrt", prose, "a wrt " },
  { "prose: mm opens inline maths", prose, "a mm" },
  { "maths: iff", maths, "a iff " },
  { "maths: // fraction", maths, "a //a" },
  { "maths: ^^ superscript", maths, "a ^^2" },
  { "maths: __ subscript", maths, "a __2" },
  { "maths: -> arrow", maths, "a ->" },
  { "maths: cc", maths, "a cc" },
  { "maths: == ", maths, "a ==" },
  { "maths: intinf", maths, "a intinf" },
  { "maths: {{ set, first choice", maths, "a {{" },
  { "maths: {{ set, second choice", maths, "a {{<C-q>" },
  { "maths: ff fraction (Tab)", maths, "a ff<Tab>" },
  { "maths: FF pattern (Tab)", maths, "a FF<Tab>" },
  { "maths: exp pattern (Tab)", maths, "a exp<Tab>" },
  { "line start: :center catch-all environment", start, "i:center<Tab>" },
  { "line start: :thm theorem (conventions)", start, "i:thm Name<Tab>" },
  { "line start: EIT itemize", start, "iEIT" },
  { "line start: ENV environment", start, "iENV" },
  { "line start: PART", start, "iPART" },
}

return function(D)
  D.make_config({ bundles = { "languages.latex" }, extra_specs = {
    -- Your NoetherVim-tex checkout, both optional sets on (the goldens use
    -- them).
    ('{ "Chiarandini/NoetherVim-tex", dir = %q, opts = { snippets = { conventions = true, acronyms = true } } }'):format(D.tex),
  } })
  local h = D.start({ file = D.root .. "/warm.tex" })
  -- One expansion first: VimTeX, LuaSnip and NoetherVim-tex load on the
  -- first tex buffer and InsertEnter.
  D.keys(h, "i")
  D.settle(h, 1500)
  D.keys(h, "<Esc>")
  local got = {}
  for i, c in ipairs(cases) do
    local file = ("%s/case%02d.tex"):format(D.root, i)
    D.write(file, vim.list_extend({ "\\documentclass{article}", "\\begin{document}" },
      vim.list_extend(vim.deepcopy(c[2].lines), { "\\end{document}" })))
    D.keys(h, "<Esc>")
    D.keys(h, ":edit " .. file .. "<CR>")
    D.lua(h, "vim.api.nvim_win_set_cursor(0, ...)", { { c[2].row + 2, c[2].col } })
    D.keys(h, c[3])
    D.settle(h, 300)
    D.keys(h, "<Esc>")
    got[c[1]] = D.lua(h, [[
      local lines = vim.api.nvim_buf_get_lines(0, 2, -2, false)
      local ls = package.loaded.luasnip
      if ls and ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
      return lines]])
    D.keys(h, ":silent! write<CR>")
  end
  D.stop(h)

  local path = D.repo .. "/tests/live/goldens/noethervim_tex.json"
  if vim.env.LIVE_RECORD == "1" then
    -- LIVE_NV_REV names an exported tree (git archive), which has no .git.
    local rev = vim.env.LIVE_NV_REV or vim.trim(vim.fn.system({ "git", "-C", D.nv, "rev-parse", "--short", "HEAD" }))
    local tex = vim.trim(vim.fn.system({ "git", "-C", D.tex, "rev-parse", "--short", "HEAD" }))
    local out = { "{", ('  "_noethervim": %s,'):format(vim.json.encode(rev)), ('  "_noethervim_tex": %s,'):format(vim.json.encode(tex)) }
    for i, c in ipairs(cases) do
      out[#out + 1] = ("  %s: %s%s"):format(vim.json.encode(c[1]), vim.json.encode(got[c[1]]), i < #cases and "," or "")
    end
    out[#out + 1] = "}"
    D.write(path, out)
    io.stdout:write(("recorded %d goldens at NoetherVim %s, NoetherVim-tex %s\n"):format(#cases, rev, tex))
    for _, c in ipairs(cases) do io.stdout:write(("  %-45s %s\n"):format(c[1], table.concat(got[c[1]], " | "))) end
    return
  end
  local text = D.read(path)
  D.ok("S45: goldens recorded", text ~= nil, "run with LIVE_RECORD=1 against the commit before snipdex")
  if not text then return end
  local want = vim.json.decode(text)
  for _, c in ipairs(cases) do D.eq("S45: " .. c[1], got[c[1]], want[c[1]]) end
end
