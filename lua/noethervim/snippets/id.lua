--- Names one snippet, durably enough to write the name down and use it again
--- after a restart or on another machine.
---
--- WHY A TRIGGER IS NOT A NAME
--- Triggers repeat on purpose. `iff` is two snippets in one file, one for
--- prose and one for maths, and `cc` is two more in different files. Anything
--- that acts on a single snippet therefore needs its origin as well, which is
--- what `loaders_store_source` records.
---
--- WHY PATHS ARE STORED RELATIVE TO AN OWNER
--- An absolute path names a machine, not a snippet. The same config on a
--- second machine puts every plugin somewhere else, and the dev config
--- symlinks `LuaSnip/` in from another tree entirely, so even the reader's own
--- files resolve outside `stdpath('config')`. Ownership therefore comes from
--- lazy's registry, exactly as `:LuaSnipEdit` resolves it, and the stored form
--- is an owner plus a path inside it.
---
--- WHAT CANNOT BE NAMED
--- A snippet whose source LuaSnip did not record. There is no fallback: load
--- order is not stable, so an ordinal would rebind the name to a different
--- snippet on some later start, which is worse than admitting the gap. Such a
--- snippet can still be switched off for the session, just not written down.

local M = {}

--- fs_realpath, not resolve(): it collapses symlinks *and* normalises case,
--- and lazy names a dev directory after the last segment of the repo string,
--- which may be spelled differently from the checkout on disk.
local function canonical(path)
  return path and (vim.uv.fs_realpath(path) or vim.fs.normalize(path)) or nil
end

local roots_cache, roots_tick

--- Plugin roots, longest first so a checkout nested inside another root is
--- attributed to the inner one.
---
--- Kept for one turn of the event loop. A picker names every loaded snippet
--- in one go, and each name would otherwise resolve every plugin directory
--- again; `vim.uv.now()` is the loop's cached time, so it changes only
--- between turns, after which a plugin added or removed is seen again.
local function plugin_roots()
  if roots_cache and roots_tick == vim.uv.now() then
    return roots_cache
  end
  local ok, lazy_config = pcall(require, 'lazy.core.config')
  if not ok then
    return {}
  end
  local roots = {}
  for name, plugin in pairs(lazy_config.plugins) do
    if plugin.dir then
      local dir = canonical(plugin.dir)
      if dir then
        table.insert(roots, { name = name, dir = dir })
      end
    end
  end
  table.sort(roots, function(a, b)
    return #a.dir > #b.dir
  end)
  roots_cache, roots_tick = roots, vim.uv.now()
  return roots
end

local owners, owners_tick = {}, nil

--- Owner of a snippet file, and the path within it.
---
--- The reader's own files are keyed from `LuaSnip/` down rather than from
--- `stdpath('config')`, because that segment is the part that is the same on
--- every machine even when the directory above it is a symlink from elsewhere.
--- @param path string
--- @return string owner  a lazy plugin name, or 'config', or 'absolute'
--- @return string rel
function M.owner(path)
  -- Kept for one turn of the event loop, like the plugin roots: every
  -- snippet of a file asks about the same path, and each answer costs a
  -- realpath call.
  if owners_tick ~= vim.uv.now() then owners, owners_tick = {}, vim.uv.now() end
  local hit = owners[path]
  if hit then return hit[1], hit[2] end
  local owner, rel = M._owner(path)
  owners[path] = { owner, rel }
  return owner, rel
end

--- `owner`, uncached.
---@param path string
---@return string owner
---@return string rel
function M._owner(path)
  local target = canonical(path) or path
  for _, root in ipairs(plugin_roots()) do
    if target == root.dir or vim.startswith(target, root.dir .. '/') then
      return root.name, target:sub(#root.dir + 2)
    end
  end
  local within = target:match('/(LuaSnip/.*)$')
  if within then
    return 'config', within
  end
  -- Nothing to anchor to. Still usable on this machine, and reported as
  -- unportable rather than silently written down as if it travelled.
  return 'absolute', target
end

--- @class noethervim.SnippetIdentity
--- @field ft string
--- @field trigger string
--- @field owner string
--- @field file string  path within the owner
--- @field line integer|nil

--- @param snip table
--- @param ft string
--- @return noethervim.SnippetIdentity|nil identity, string|nil reason
function M.identity(snip, ft)
  local ok, ls = pcall(require, 'luasnip')
  if not ok then
    return nil, 'luasnip is not loaded'
  end
  local src = ls.snippet_source.get(snip)
  if not src or not src.file then
    return nil, 'LuaSnip recorded no source for this snippet'
  end
  local owner, rel = M.owner(src.file)
  return {
    ft = ft,
    trigger = snip.trigger,
    owner = owner,
    file = rel,
    line = src.line,
  }
end

--- Text form, for comparing two identities in memory.
---
--- The line is included, because without it two snippets sharing a trigger in
--- one file are the same identity, and `iff` in NoetherVim-tex's acronyms.lua
--- is exactly that. It is the only part that distinguishes them.
---
--- This is deliberately not what the stored file is indexed by. A line moves
--- whenever anything is inserted above the snippet, so a key built from one
--- goes stale on an edit that changed nothing about the snippet. Records are
--- stored as a list and matched by noethervim.snippets.store, which treats
--- the line as a tie-break rather than part of the match, and skips the
--- invalidated husks a file reload leaves behind.
--- @param id noethervim.SnippetIdentity
--- @return string
function M.key(id)
  return table.concat(
    { id.ft, id.owner, id.file, id.trigger, tostring(id.line) },
    '\0'
  )
end

--- Which of the snippets sharing its trigger in its file `snip` is, counted
--- in the order the file writes them, and how many there are: `iff` for
--- prose and `iff` for maths are the 1st and 2nd of 2.
---
--- WHY A COUNT AND NOT THE LINE
--- A line moves whenever anything is added above the snippet, and two
--- snippets of one trigger sit a few lines apart, so a line hint that goes
--- stale by exactly that gap names the other one. Their order in the file
--- holds through any such edit, and changes only when the file adds or
--- removes a snippet with that same trigger.
--- @param snip table
--- @param ft string
--- @param list? table[] snippets of `ft` to count among; all loaded ones by default
--- @return integer nth its place, 0 when it has no recorded source
--- @return integer total how many share the trigger in its file
function M.nth(snip, ft, list)
  local me = M.identity(snip, ft)
  if not me then return 0, 0 end
  if not list then
    local ls = require('luasnip')
    list = vim.list_extend(vim.list_extend({}, ls.get_snippets(ft) or {}),
      ls.get_snippets(ft, { type = 'autosnippets' }) or {})
  end
  local same = {}
  for _, other in ipairs(list) do
    if not other.invalidated and other.trigger == snip.trigger then
      local o = M.identity(other, ft)
      if o and o.owner == me.owner and o.file == me.file then
        same[#same + 1] = { snip = other, line = o.line or 0 }
      end
    end
  end
  table.sort(same, function(a, b) return a.line < b.line end)
  for i, entry in ipairs(same) do
    if entry.snip == snip then return i, #same end
  end
  return 0, #same
end

return M
