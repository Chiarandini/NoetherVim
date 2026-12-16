-- S39: a fresh config without LuaSnip/: a <C-e> copy, saved, expands
-- without a restart. S40: a snippet file of yours saved in instance A:
-- instance B expands the change without a restart.

local function s39(D)
  D.make_config({ snippets_dir = false })
  D.ok("S39: no LuaSnip/ to begin with", vim.uv.fs_stat(D.config() .. "/LuaSnip") == nil)
  local h = D.start({ file = D.root .. "/a.md" })
  D.eq("S39: h1 is friendly's", D.expand(h, "h1"), "# ")
  D.picker(h)
  D.row(h, "h1", "friendly-snippets", "markdown")
  D.keys(h, "<C-e>")
  D.wait(h, function() return D.lua(h, "return vim.api.nvim_buf_get_name(0)"):find("LuaSnip/markdown/friendly%-snippets%.lua$") end,
    "the copy's file")
  D.keys(h, ":%s/^# /#! /<CR>")
  D.keys(h, ":w<CR>")
  D.keys(h, ":e " .. D.root .. "/a.md<CR>")
  D.wait(h, function() return D.expand(h, "h1") == "#! " end, "h1 to expand the copy", 10000)
  D.ok("S39: the copy expands without a restart", true)
  D.stop(h)
end

local function s40(D)
  D.make_config({})
  local a = D.start({ file = D.root .. "/a.md" })
  local b = D.start({ file = D.root .. "/b.md" })
  D.eq("S40: B expands your b", D.expand(b, "b"), "****")
  D.keys(a, ":e " .. D.config() .. "/LuaSnip/markdown.lua<CR>")
  D.keys(a, ":%s/\\*\\*\\*\\*/++++/<CR>")
  D.keys(a, ":w<CR>")
  D.wait(b, function() return D.expand(b, "b") == "++++" end, "B to expand the change", 10000)
  D.ok("S40: B expands the change without a restart", true)
  D.stop(a)
  D.stop(b)
end

return function(D)
  local base = D.root
  D.root = base .. "-s39"
  s39(D)
  D.root = base .. "-s40"
  s40(D)
end
