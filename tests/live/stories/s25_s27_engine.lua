-- S25: vim.snippet.expand("a${1}b${2}c"), type, Tab: the cursor at the
-- second tabstop (NoetherVim's Tab, overridden for LuaSnip, still serves
-- Neovim's own snippets).
-- S27: your conditional fxiff against a plugin's: where your condition
-- holds, yours expands; elsewhere the plugin's expands, and its row reads
-- `may lose`.

--- A line holding `prefix` (set, not typed), then `trigger<Tab>` typed at
--- its end; returns the line.
local function expand_after(D, h, prefix, trigger)
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { ... })", { prefix })
  D.keys(h, "<Esc>")
  D.keys(h, "A" .. trigger)
  D.keys(h, "<Tab>")
  local line = D.probe(h, "line")
  D.keys(h, "<Esc>")
  return line
end

return function(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })

  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "i")
  D.keys(h, '<Cmd>lua vim.snippet.expand("a${1}b${2}c")<CR>', { burst = true })
  D.keys(h, "X")
  D.keys(h, "<Tab>")
  D.keys(h, "Y")
  D.eq("S25: Tab reaches the second tabstop", D.probe(h, "line"), "aXbYc")
  D.keys(h, "<Esc>")

  D.eq("S27: where your condition holds, yours", expand_after(D, h, "x! ", "fxiff"), "x! mine")
  D.eq("S27: elsewhere, the plugin's", expand_after(D, h, "", "fxiff"), "if and only if")
  local rows = D.lua(h, [[
    local out = {}
    for _, r in ipairs(require("snipdex").snippets({ win = 0 })) do
      if r.collection == "fx-lua" and vim.tbl_contains(r.triggers, "fxiff") then
        out[#out + 1] = { r.name or "?", r.may_lose_to and r.may_lose_to.collection or "-" }
      end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out]])
  D.eq("S27: both plugin rows may lose to yours", rows, { { "fxiff maths", "@user" }, { "fxiff prose", "@user" } })
  D.picker(h)
  D.row(h, "fxiff", "fx-lua", "markdown")
  local line = D.probe(h, "picker_current_line") or ""
  D.ok("S27: the row reads on, may lose", line:match("^on%s+may lose") ~= nil, line)
  D.close(h)
  D.stop(h)
end
