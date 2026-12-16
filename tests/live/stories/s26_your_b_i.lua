-- S26: your own selection-wrapping `b` and `i` (your
-- ~/.config/nvim/LuaSnip/markdown.lua, copied read-only; LIVE_USER_SNIPPETS
-- names another root) expand as their goldens say (snipdex
-- tests/goldens/user_markdown_spec.lua), typed with NoetherVim's keys:
-- <Tab> expands and jumps, and <Tab> on a selection cuts it for the next
-- snippet.

local function run(D, h, line, col, keys)
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })", { line })
  D.keys(h, "<Esc>")
  D.lua(h, "vim.api.nvim_win_set_cursor(0, { 1, ... })", { col })
  D.keys(h, keys)
  local got = D.probe(h, "line")
  D.keys(h, "<Esc>")
  D.lua(h, "local ls = package.loaded.luasnip; if ls then pcall(ls.unlink_current) end")
  return got
end

return function(D)
  local root = vim.fs.normalize(vim.env.LIVE_USER_SNIPPETS or "~/.config/nvim/LuaSnip")
  local src = root .. "/markdown.lua"
  if not vim.uv.fs_stat(src) then return D.skip("no " .. src) end
  D.make_config({ user_files = { ["markdown.lua"] = vim.fn.readfile(src), ["markdown/extra.lua"] = false } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("S26: b, typed", run(D, h, "x ", 0, "Ab<Tab>word<Tab>Z"), "x **word**Z")
  D.eq("S26: i, typed", run(D, h, "x ", 0, "Ai<Tab>word<Tab>Z"), "x _word_Z")
  D.eq("S26: b, around a selection", run(D, h, "x word y", 2, "viw<Tab>b<Tab><Tab>Z"), "x **word**Z y")
  D.eq("S26: i, around a selection", run(D, h, "x two words y", 2, "vee<Tab>i<Tab><Tab>Z"), "x _two words_Z y")
  local mid = run(D, h, "", 0, "Averb<Tab>")
  D.ok("S26: no expansion mid-word", mid:match("^verb%s*$") ~= nil, mid)
  D.stop(h)
end
