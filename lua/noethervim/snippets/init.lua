--- What your snippet files may call.
---
---   local replaces = require("noethervim.snippets").replaces
---
--- Everything else under noethervim.snippets is internal.

local M = {}

--- Your snippet, standing in for one a plugin ships.
---
--- While yours is loaded, the one `original` names is switched off. The link
--- lives in your snippet file, so it holds on every machine your config
--- reaches, and deleting your snippet brings the original back. Renaming
--- your trigger changes nothing about which snippet is replaced.
---
--- `original` has the shape of a `snippets_disabled` entry in
--- lua/user/config.lua: `owner` and `file` name the plugin's file, `trigger`
--- the snippet in it, and leaving `trigger` out replaces every snippet in the
--- file. `ft` defaults to the filetype your snippet is loaded for.
---
--- Copying a snippet with <C-e> in the snippet picker, or <LocalLeader>ce in
--- a plugin's snippet file, writes this for you.
---
--- WHY A WRAPPER AND NOT A FIELD
--- LuaSnip keeps only the context fields it knows (trig, name, priority, ...)
--- when it builds a snippet, so `s({ trig = "x", replaces = ... })` would be
--- dropped before anything could read it. The wrapper sets it on the built
--- snippet instead.
---
--- A malformed `original` warns and replaces nothing, rather than raising:
--- an error here would stop LuaSnip loading the whole file, taking every
--- other snippet in it down with this one.
---@param original noethervim.DisabledSnippet
---@param snip table a LuaSnip snippet
---@return table snip the same snippet
function M.replaces(original, snip)
  if type(original) ~= "table" or type(original.owner) ~= "string"
    or type(original.file) ~= "string" then
    local where = debug.getinfo(2, "Sl")
    vim.notify(("replaces() at %s:%d needs `owner` and `file`; this snippet "
      .. "replaces nothing until it has them."):format(
        vim.fn.fnamemodify(where and where.source:sub(2) or "?", ":~"),
        where and where.currentline or 0), vim.log.levels.WARN)
    return snip
  end
  if type(snip) == "table" then snip.noethervim_replaces = original end
  return snip
end

return M
