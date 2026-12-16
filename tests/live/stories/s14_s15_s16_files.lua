-- S14: <C-e> on friendly's bold/b: an `ms` copy in
-- LuaSnip/markdown/friendly-snippets.lua; saving it unchanged reads
-- `identical`; after an edit and a save both aliases expand the copy in
-- markdown, and in rmd the original still expands.
-- S15: :e a friendly JSON file: readonly and nomodifiable; the notice
-- once; <LocalLeader>cs opens file mode on the snippet under the cursor;
-- <LocalLeader>ce inserts its copy.
-- S16: :LuaSnipEdit in markdown: your files first; plugin files tagged
-- read-only.

local function copy_status(D, h, trig)
  -- In markdown: the window shows the copy's Lua file meanwhile.
  return D.lua(h, [[
    for _, r in ipairs(require("snipdex").snippets({ ft = "markdown" })) do
      if r.collection == "@user" and vim.tbl_contains(r.triggers, ...) then return r.copy and r.copy.status or "none" end
    end]], { trig })
end

local function s14(D)
  D.make_config({ without = { "fx-vscode" }, user_files = { ["markdown.lua"] = { 'local ls = require("luasnip")', "return {}" } } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.picker(h)
  D.row(h, "b", "friendly-snippets", "markdown")
  D.keys(h, "<C-e>")
  local copy = D.config() .. "/LuaSnip/markdown/friendly-snippets.lua"
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)") == vim.uv.fs_realpath(D.config()) .. "/LuaSnip/markdown/friendly-snippets.lua"
    or D.lua(h, "return vim.api.nvim_buf_get_name(0)") == copy end, "the copy's buffer")
  local text = table.concat(D.probe(h, "lines"), "\n")
  D.ok("S14: the copy is an ms() of both aliases", text:find('ms({ { trig = "bold" }, { trig = "b" }', 1, true) ~= nil, text)
  D.keys(h, ":w<CR>")
  D.wait(h, function() return copy_status(D, h, "b") == "identical" end, "the copy to read identical")
  D.ok("S14: saved unchanged, the copy reads identical", true)
  D.keys(h, ":%s/\\*\\*/__/g<CR>")
  D.keys(h, ":w<CR>")
  D.wait(h, function() return copy_status(D, h, "b") == "ok" end, "the copy to read ok")
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.eq("S14: b expands the copy in markdown", D.expand(h, "b"), "____ ")
  D.eq("S14: bold expands the copy in markdown", D.expand(h, "bold"), "____ ")
  D.keys(h, ":e " .. D.root .. "/a.rmd<CR>")
  D.eq("S14: rmd is rmd", D.lua(h, "return vim.bo.filetype"), "rmd")
  D.eq("S14: in rmd the original still expands", D.expand(h, "b"), "**** ")
  D.stop(h)
end

local function s15(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  local plugin = D.data .. "/" .. D.app .. "/lazy/friendly-snippets"
  local json = plugin .. "/snippets/markdown.json"
  D.keys(h, ":e " .. json .. "<CR>")
  -- The notice opens focused, so <Esc> closes it.
  D.wait(h, function() return D.screen(h):find("These snippets come with friendly-snippets", 1, true) end, "the notice")
  D.keys(h, "<Esc>")
  D.settle(h, 300)
  D.eq("S15: back in the JSON file", D.lua(h, "return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':t')"), "markdown.json")
  D.eq("S15: readonly, nomodifiable", D.lua(h, "return { vim.bo.readonly, vim.bo.modifiable }"), { true, false })
  D.keys(h, ":e " .. plugin .. "/snippets/global.json<CR>")
  D.settle(h, 800)
  D.eq("S15: the next file opens read-only too", D.lua(h, "return vim.bo.readonly"), true)
  D.ok("S15: and the notice does not come again", not D.screen(h):find("These snippets come with", 1, true), D.screen(h))

  D.keys(h, ":e " .. json .. "<CR>")
  D.keys(h, ":call search('\"header 2\"')<CR>")
  local ll = D.lua(h, "return vim.fn.keytrans(vim.g.maplocalleader or '\\\\')")
  D.keys(h, ll .. "cs")
  D.wait(h, function() return (D.probe(h, "picker_title") or ""):find("markdown.json", 1, true) end, "the file-mode picker")
  D.wait(h, function() return (D.probe(h, "picker_current_line") or ""):find(" h2 ", 1, true) end, "the cursor on h2")
  D.ok("S15: file mode opens on the snippet under the cursor", true)
  D.close(h)
  D.keys(h, ll .. "ce")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/markdown/friendly%-snippets%.lua$") end,
    "the copy's file")
  local text = table.concat(D.probe(h, "lines"), "\n")
  D.ok("S15: the copy of h2 is inserted, unsaved", text:find('name = "header 2"', 1, true) ~= nil
    and D.lua(h, "return vim.bo.modified"), text)
  D.keys(h, ":w<CR>")
  D.stop(h)
end

local function s16(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  D.keys(h, ":LuaSnipEdit<CR>")
  D.wait(h, function() return #(D.probe(h, "picker_lines") or {}) > 0 end, "the filetype prompt")
  local fts = D.probe(h, "picker_lines")
  D.ok("S16: markdown is offered first", (fts[1] or ""):find("markdown", 1, true) ~= nil, vim.inspect(fts))
  D.keys(h, "<CR>")
  D.wait(h, function()
    local l = D.probe(h, "picker_lines") or {}
    return #l > 2 and table.concat(l, "\n"):find("read-only", 1, true)
  end, "the file list")
  local lines = vim.tbl_filter(function(l) return l ~= "" end, D.probe(h, "picker_lines"))
  local first_plugin
  for i, l in ipairs(lines) do
    if l:find("read-only", 1, true) then first_plugin = first_plugin or i end
  end
  -- Yours are named by the tree they sit in, your config directory.
  local function is_yours(l) return l:find("config/" .. D.app .. " · ", 1, true) ~= nil end
  D.eq("S16: your two files", #vim.tbl_filter(is_yours, lines), 2)
  D.ok("S16: yours first", first_plugin == 3 and is_yours(lines[1]) and is_yours(lines[2]), table.concat(lines, "\n"))
  D.ok("S16: every plugin file tagged read-only", #vim.tbl_filter(function(l) return not is_yours(l)
    and not l:find("(read-only)", 1, true) end, lines) == 0, table.concat(lines, "\n"))
  D.close(h)
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s14"
  s14(D)
  D.root = base .. "-s15"
  s15(D)
  D.root = base .. "-s16"
  s16(D)
end
