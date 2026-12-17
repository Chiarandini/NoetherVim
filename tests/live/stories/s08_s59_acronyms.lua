-- NoetherVim-tex's acronyms collection, off by default (its manifest).
-- S08: in a tex buffer, the collections view: acronyms on (<C-y>): wlog
-- expands in tex, and still does after a restart.
-- S59: from a markdown buffer, the collections view: acronyms on for tex
-- (<A-f>, on+auto): {NoetherVim-tex/acronyms, ft = tex, on} is written;
-- wlog expands in tex.

local function wlog(D, h)
  -- As the goldens type it: an autosnippet, in prose.
  return D.typed_after(h, "Hence ", " wlog ")
end

local function in_tex(D, h, file)
  D.keys(h, ":e " .. D.tex_file(file, { "Hence " }) .. "<CR>")
  D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })")
end

--- On a copy of your config, whose NoetherVim-tex spec sets
--- `snippets = { conventions = true, acronyms = true }`: the converter
--- moves both into snippet-policy.json at the first start, and says the
--- option can go (S19 at L3, on your real input).
local function yours(D)
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex", { "Hence " })
  local h = D.start({ file = tex })
  D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })")
  local n = D.notice(h, "converted", 15000)
  local said = D.probe(h, "messages_with", "moved to snippet-policy.json")
  D.ok("yours: the converter reports once, naming the option", #n == 1 and #said == 1
    and said[1].msg:find("NoetherVim-tex's `snippets` option", 1, true), vim.inspect(said))
  local recs = vim.tbl_map(function(r) return r.collection .. " " .. r.state end, D.probe(h, "all_records") or {})
  table.sort(recs)
  D.eq("yours: both sets on, as records", recs, { "NoetherVim-tex/acronyms on", "NoetherVim-tex/conventions on" })
  D.eq("yours: wlog expands", wlog(D, h), "Hence  without loss of generality ")
  h = D.restart(h, { file = tex })
  D.settle(h, 1500)
  D.eq("yours: a second start converts nothing and says nothing", #D.probe(h, "kinds", "converted"), 0)
  D.stop(h)
end

local function s08(D)
  if D.copy_of then return yours(D) end
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex", { "Hence " })
  local h = D.start({ file = tex })
  D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })")
  D.eq("S08: off by default: wlog stays", wlog(D, h), "Hence  wlog ")
  D.collections(h)
  local line = D.coll_line(h, "NoetherVim-tex/acronyms") or ""
  D.ok("S08: acronyms reads off, by default", line:match("^off%s+default") ~= nil, line)
  D.coll(h, "NoetherVim-tex/acronyms")
  D.keys(h, "<C-y>")
  -- NoetherVim's own collections are not held back by the gate: on is
  -- on+auto, and acronyms are autosnippets.
  D.wait(h, function() return ((D.coll_line(h, "NoetherVim-tex/acronyms") or ""):match("^(%S+)")) == "on+auto" end, "acronyms on")
  D.close(h)
  D.eq("S08: wlog expands in tex", wlog(D, h), "Hence  without loss of generality ")
  local recs = D.probe(h, "records") or {}
  D.eq("S08: one collection record", vim.tbl_map(function(r) return { r.collection, r.ft or "-", r.state } end, recs),
    { { "NoetherVim-tex/acronyms", "-", "on" } })
  h = D.restart(h, { file = tex })
  D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })")
  D.eq("S08: and after a restart", wlog(D, h), "Hence  without loss of generality ")
  D.stop(h)
end

local function s59(D)
  -- Your NoetherVim-tex option switches acronyms on everywhere already.
  if D.copy_of then return D.ok("S59: runs on the fresh config (your option has acronyms on)", true) end
  D.make_config({ tex = true })
  local h = D.start({ file = D.root .. "/a.md" })
  D.collections(h)
  D.coll(h, "NoetherVim-tex/acronyms")
  D.keys(h, "<A-f>")
  -- One filetype it serves (tex): no filetype prompt; then the value.
  -- Every acronym is an autosnippet, so "on" (autosnippets held back)
  -- would switch on nothing: only off and on+auto are offered, and
  -- on+auto writes only the collection record (its autosnippets are not
  -- held back).
  local choices = D.wait(h, function()
    local lines = D.probe(h, "picker_lines") or {}
    local out = {}
    for _, l in ipairs(lines) do
      local v = l:match("^%d+%.%s+(%S+)$")
      if v then out[#out + 1] = v end
    end
    return #out > 0 and (D.probe(h, "picker_title") or ""):find("in tex", 1, true) and out
  end, "the value prompt")
  D.eq("S59: offered off and on+auto only (all autosnippets)", choices, { "off", "on+auto" })
  D.choose(h, "on+auto")
  D.close(h)
  local recs = D.probe(h, "records") or {}
  D.eq("S59: {NoetherVim-tex/acronyms, ft = tex, on}, and nothing else",
    vim.tbl_map(function(r) return { r.collection, r.ft or "-", r.kind or "-", r.state } end, recs),
    { { "NoetherVim-tex/acronyms", "tex", "-", "on" } })
  in_tex(D, h, D.root .. "/b.tex")
  D.eq("S59: wlog expands in tex", wlog(D, h), "Hence  without loss of generality ")
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s08"
  s08(D)
  D.root = base .. "-s59"
  s59(D)
end
