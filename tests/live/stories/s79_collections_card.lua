-- S79: the collections view as an overview (SearchLeader+cS): its title
-- counts the collections and those on here; rows go yours, NoetherVim's,
-- plugins', a manifest's entries drawn under their plugin, each with how
-- many of its snippets apply here; the preview is the collection's card:
-- its value here and why, what of it is in this buffer by file with
-- examples, your choices on it with their line, and where it comes from.

local function at_body(D, h) D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })") end

local function open(D, h)
  D.keys(h, "<Esc>")
  D.keys(h, "<Space>cS")
  D.wait(h, function()
    return ((D.probe(h, "picker_title") or ""):find("Collections (", 1, true)) and #(D.probe(h, "picker_lines") or {}) > 0
  end, "the collections view")
end

--- The card for `id`, once the preview shows it.
local function card(D, h, id)
  D.coll(h, id)
  return D.wait(h, function()
    local l = D.probe(h, "preview_lines") or {}
    local text = table.concat(l, "\n")
    return text:find(id, 1, true) and text:find("From", 1, true) and text
  end, "the card for " .. id)
end

return function(D)
  D.make_config({ tex = true, policy = {
    '{"collection":"friendly-snippets","file":"snippets/latex.json","state":"off"}',
  } })
  local h = D.start({ file = D.tex_file(D.root .. "/a.tex") })
  at_body(D, h)
  D.keys(h, "i<Esc>")
  open(D, h)
  local title = D.probe(h, "picker_title") or ""
  D.ok("S79: the title counts the collections on here",
    title:match("^Collections %(tex%) · %d+ of %d+ on here$") ~= nil, title)

  local lines = D.probe(h, "picker_lines") or {}
  local order = {}
  for _, l in ipairs(lines) do
    local name = l:match("^%S+%s+%S+%s+(.-)%s%s") -- glyph, value, name
    if name then order[#order + 1] = vim.trim(name) end
  end
  D.eq("S79: yours first, then NoetherVim's with its sets drawn under it", vim.list_slice(order, 1, 4),
    { "@user", "NoetherVim-tex", "├ acronyms", "└ conventions" })
  local fr = D.coll_row(h, "friendly-snippets")
  local n = D.lua(h, [[return #require("snipdex").snippets({ ft = "tex" }, { collection = "friendly-snippets" })]])
  D.eq("S79: a row counts the collection's snippets here", fr and fr.here, n)

  local text = card(D, h, "friendly-snippets")
  for _, want in ipairs({
    "Here (tex)", "NoetherVim's default for plugins in tex", "<a-f> switches it on for one filetype",
    "In this buffer", "latex.json", "Your choices", "snippets/latex.json, everywhere",
    "line 5", "found by convention",
  }) do
    D.ok("S79: friendly's card says " .. want, text:find(want, 1, true) ~= nil, text)
  end
  text = card(D, h, "NoetherVim-tex/acronyms")
  D.ok("S79: acronyms' card: off as it ships, not loaded yet", text:find("it ships off", 1, true)
    and text:find("not loaded yet", 1, true), text)
  text = card(D, h, "NoetherVim-tex")
  D.ok("S79: NoetherVim-tex's card lists its files with examples", text:find("math.lua", 1, true)
    and text:find("its manifest", 1, true), text)
  D.close(h)
  D.stop(h)
end
