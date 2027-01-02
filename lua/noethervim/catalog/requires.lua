--- What the enabled bundles need installed, and the warning at startup when
--- one of them cannot work.
---
--- Read from each bundle's `---@requires` header (noethervim.catalog.meta),
--- the same list `:checkhealth noethervim` reports in full. The warning is
--- the short form of that report, limited to what a bundle cannot do
--- without: an optional tool that is missing is a feature you may never
--- reach for, and naming it every session would teach you to skip the
--- message.
---
--- WHEN IT IS SAID
--- Where it matters, not on every start. A tool for a filetype (`ft=` on its
--- `@requires` line: latexmk for tex) is named the first time a file of that
--- type opens, so `nvim paper.tex` without latexmk says so and a `git
--- commit` does not. A tool the whole session uses (gh, tmux) is named only
--- when Neovim starts with no file to open: a session started to work in,
--- rather than to edit one thing and leave.
---
--- WHY EVERY SESSION, NOT ONCE
--- Each tool is named once a session, and again the next while it is still
--- missing. The first launch after enabling a bundle is the one most likely
--- to bury a one-off message: lazy.nvim and Mason are installing, and the
--- screen is full of their progress. `tool_warnings` in lua/config.lua
--- silences it, for one tool or for all; `:checkhealth` reports missing
--- tools either way.

local M = {}

local meta = require('noethervim.catalog.meta')

--- Whether a requirement is met. nil for `note`, which names something
--- Neovim cannot look for (a shared library, a vault path).
---@param r noethervim.BundleRequirement
---@return boolean?
function M.present(r)
  if r.kind == 'exe' then
    return vim.fn.executable(r.value) == 1
  elseif r.kind == 'env' then
    return (vim.env[r.value] or '') ~= ''
  elseif r.kind == 'app' then
    -- GUI applications are not on PATH on macOS, so fs_stat the bundle.
    -- Elsewhere they usually are, so fall back to a normal probe.
    if vim.fn.has('mac') == 1 then
      return vim.uv.fs_stat('/Applications/' .. r.value .. '.app') ~= nil
    end
    return vim.fn.executable(r.value:lower()) == 1
  end
  return nil
end

--- Whether `tool_warnings` in lua/config.lua keeps the startup warning
--- quiet about `r`. Keyed by the name the warning shows: the executable,
--- the environment variable or the application.
---@param r noethervim.BundleRequirement
---@return boolean
function M.silenced(r)
  local setting = require('noethervim.config').get().tool_warnings
  if setting == false then return true end
  return type(setting) == 'table' and setting[r.value] == false
end

--- Required tools the enabled bundles are missing, in bundle order.
---@return { bundle: noethervim.BundleMeta, req: noethervim.BundleRequirement }[]
function M.missing()
  local out = {}
  local dir = meta.dir()
  if not dir then return out end
  local keys = vim.tbl_keys(meta.enabled())
  table.sort(keys)
  for _, key in ipairs(keys) do
    local bundle = meta.get(dir, key)
    for _, r in ipairs(bundle and bundle.requires or {}) do
      if not r.optional and M.present(r) == false then
        out[#out + 1] = { bundle = bundle, req = r }
      end
    end
  end
  return out
end

--- `name` as a key in a Lua table: `latexmk`, `["rust-analyzer"]`.
---@param name string
---@return string
local function lua_key(name)
  return name:match('^[%a_][%w_]*$') and name or ('[%q]'):format(name)
end

--- Name `list`'s tools, with what each is for, how to install it and how to
--- stop the warning. Says nothing for an empty list.
---@param list { bundle: noethervim.BundleMeta, req: noethervim.BundleRequirement }[]
function M.warn(list)
  local entries, keys, seen, count = {}, {}, {}, 0
  for _, m in ipairs(list) do
    local r = m.req
    count = count + 1
    local what = r.label ~= r.value and ('%s (%s)'):format(r.label, r.value) or r.value
    entries[#entries + 1] = ('  %s: %s%s'):format(m.bundle.name, what,
      r.why and (' -- ' .. r.why) or '')
    local off_path = r.value == 'rust-analyzer' and require('noethervim.languages.rust.analyzer').off_path()
    if off_path or r.install then
      entries[#entries + 1] = '    ' .. (off_path or r.install)
    end
    if not seen[r.value] then
      seen[r.value] = true
      keys[#keys + 1] = lua_key(r.value) .. ' = false'
    end
  end
  if #keys == 0 then return end

  local lines = {
    count == 1 and 'A bundle you enabled needs a tool that is not installed:'
      or 'Tools your enabled bundles need are not installed:',
    '',
  }
  vim.list_extend(lines, entries)
  vim.list_extend(lines, {
    '',
    ':checkhealth noethervim lists what every enabled bundle needs.',
    'To stop this warning, put this in lua/config.lua:',
    ('  tool_warnings = { %s }'):format(table.concat(keys, ', ')),
  })
  vim.notify(table.concat(lines, '\n'), vim.log.levels.WARN, { title = 'NoetherVim' })
end

local missing_cache ---@type { bundle: noethervim.BundleMeta, req: noethervim.BundleRequirement }[]?
local warned = {} ---@type table<string, true>

--- The missing tools `pred` picks that this session has not named yet, and
--- none that `tool_warnings` silences. Marks them named. What is missing is
--- worked out once a session, on first use, and looked for once more before it
--- is named: you may have installed it since.
---@param pred fun(r: noethervim.BundleRequirement): boolean
---@return { bundle: noethervim.BundleMeta, req: noethervim.BundleRequirement }[]
local function due(pred)
  missing_cache = missing_cache or M.missing()
  local out = {}
  for _, m in ipairs(missing_cache) do
    -- By tool, not by bundle: curl is needed by two, and is one thing to install.
    local key = m.req.kind .. ':' .. m.req.value
    if not warned[key] and not M.silenced(m.req) and pred(m.req) and M.present(m.req) == false then
      warned[key] = true
      out[#out + 1] = m
    end
  end
  return out
end

--- Name missing tools where they matter (see WHEN IT IS SAID): the
--- session-wide ones now if Neovim started with no file, and each filetype's
--- on its first file, including any already open. Called once, at VeryLazy,
--- so reading the bundle headers is not on the startup path.
function M.setup()
  if #vim.api.nvim_list_uis() == 0 then return end
  if vim.fn.argc() == 0 then
    M.warn(due(function(r) return r.ft == nil end))
  end

  -- A compound filetype (`markdown.pandoc`) counts as each of its parts.
  local function check(ft)
    if ft == '' then return end
    local parts = vim.split(ft, '.', { plain = true, trimempty = true })
    M.warn(due(function(r)
      if not r.ft then return false end
      for _, part in ipairs(parts) do
        if vim.tbl_contains(r.ft, part) then return true end
      end
      return false
    end))
  end
  local done = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local ft = vim.bo[buf].filetype
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == '' and not done[ft] then
      done[ft] = true
      check(ft)
    end
  end
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('noethervim.requires', { clear = true }),
    desc = 'noethervim: name a missing tool on the first file it is for',
    callback = function(ev)
      if vim.bo[ev.buf].buftype == '' then check(ev.match) end
    end,
  })
end

return M
