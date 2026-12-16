--- `replaces(...)`, for snippet copies made before NoetherVim's snippets
--- moved to snipdex (docs/design/snippets.md §12.1).
---
--- PERMANENT. Copies written by earlier versions start with
--- `local replaces = require("noethervim.snippets").replaces`, and a copy
--- file is yours: nothing rewrites it. If this module went, `require` would
--- fail and LuaSnip would load nothing from that file. So it stays, a
--- one-line forward to snipdex's, which reads the old link shape
--- (`{ owner, file, trigger?, nth?, line?, ft? }`) by the old rules. Without
--- snipdex the snippet loads as a plain snippet of yours.

local M = {}

---@param original table the link: old shape or snipdex's
---@param snip table a LuaSnip snippet or multisnippet
---@return table snip the same object
function M.replaces(original, snip)
  local ok, sd = pcall(require, "snipdex")
  if ok and sd.replaces then return sd.replaces(original, snip) end
  return snip
end

return M
