--- Every key NoetherVim or you are responsible for, and what became of it.
---
--- Two questions, asked apart. What happened to the key: NoetherVim's record
--- of it (noethervim.default's `owned` and `yielded`) against the mapping in
--- place now. Who made that mapping: its script id, the file of its callback,
--- or the lazy.nvim `keys` that declare it. Nothing is compared with an
--- earlier state, so a key mapped late (a scheduled callback, a plugin that
--- has just loaded) is described as truly as one mapped at startup.
---
---                               made by NoetherVim  you        another
---   NoetherVim has a record     CORE                OVERRIDE   REPLACED
---   no record                   CORE                USER       PLUGIN
---   a record, nothing mapped    DELETED
---
--- One of Neovim's default mappings counts as a record when you map over it
--- or delete it; one still in place is left out. A record with nothing
--- mapped because its key set or plugin is off is left out too.

local M = {}

local MODES = { "n", "x", "s", "o", "i", "c", "t" }

---@alias noethervim.KeyStatus "CORE"|"USER"|"OVERRIDE"|"REPLACED"|"DELETED"|"PLUGIN"

---@class noethervim.KeyItem
---@field status noethervim.KeyStatus
---@field mode string     a single mode: a Visual and Select key is two items
---@field lhs string      as nvim_get_keymap reports it
---@field desc string
---@field origin string   a bundle's name, "core", "user", a plugin's name, or "" when unknown
---@field buflocal? true
---@field was? string     what the key did before you or a plugin took it
---@field rec? noethervim.DefaultRecord

--- One name per key, whichever way it was written: Neovim keeps some keys
--- (`<C-L>`) in two encodings, so the raw lhs is not one.
---@param mode string
---@param lhs string
local function id_of(mode, lhs) return mode .. " " .. vim.keycode(lhs) end

---@param lhs string
local function is_plug(lhs) return lhs:lower():find("<plug>", 1, true) ~= nil end

--- Who made the mapping `km`, and the file or plugin that says so.
---@param km table
---@param mode string
---@param defaults table<string, table>
---@return "distro"|"user"|"nvim"|"other" who, string? file, string? plugin
local function maker(km, mode, defaults)
  local default, source = require("noethervim.default"), require("noethervim.inspect.source")
  local user = require("noethervim.user_layer")
  if default.class(km.sid) == "distro" then return "distro" end
  -- Before Neovim's: `vim.lsp.buf.rename` on a key of yours is a function of
  -- Neovim's, and the mapping is yours.
  if user.made_by_config(km, mode) then return "user" end
  if source.is_nvim_default(km) then return "nvim" end
  if km.sid == -8 and not km.callback and defaults[id_of(mode, km.lhs)] then
    local was = defaults[id_of(mode, km.lhs)]
    if was.rhs == km.rhs and not was.callback then return "nvim" end
  end
  local file = not source.is_lazy_stub(km) and source.callback_file(km.callback) or nil
  -- A key a unit's plugin config maps by hand.
  if file and source.origin_of_file(file) then return "distro", file end
  return "other", file, file and user.plugin_of(file) or source.plugin_from_rhs(km.rhs)
end

---@param buf integer the buffer whose own mappings are included
---@param opts? { plugins?: boolean } plugins: include third-party plugins' keys
---@return noethervim.KeyItem[]
function M.collect(buf, opts)
  local default, source = require("noethervim.default"), require("noethervim.inspect.source")
  local rows = require("noethervim.keymaps.rows")
  local plugins = opts and opts.plugins

  local defaults = {} ---@type table<string, table>
  for key, m in pairs(default.nvim_defaults) do defaults[id_of(key:match("^%S+"), m.lhs)] = m end
  local yielded = {} ---@type table<string, noethervim.DefaultRecord>
  for _, rec in ipairs(default.yielded) do
    -- A buffer row that yielded says nothing about the global key.
    if rec.kind == "map" and not rec.buffer then
      for _, mode in ipairs(default.single_modes(rec.mode)) do yielded[id_of(mode, rec.name)] = rec end
    end
  end

  local items = {} ---@type noethervim.KeyItem[]
  ---@param rec noethervim.DefaultRecord
  local function origin_of(rec, mode, lhs)
    local site = source.site(rec.source, rec.plugin, lhs, mode, true)
    return source.origin_of_file(site and site.file) or "core"
  end

  local mapped = {} ---@type table<string, true>
  ---@param km table
  local function live(km, mode)
    if is_plug(km.lhs) then return end
    local id, global = id_of(mode, km.lhs), km.buffer == 0
    if global then mapped[id] = true end
    local who, file, plugin = maker(km, mode, defaults)
    if who == "nvim" then return end

    local item = { mode = mode, lhs = km.lhs, desc = km.desc or "", buflocal = not global or nil } ---@type table
    local taken = global and (default.owned.map[id] or yielded[id]) or nil
    if taken and taken.off then taken = nil end
    if who == "distro" then
      item.status = "CORE"
      if not file then
        item.rec = taken
        if not global then
          local declared = rows.buffer_source(buf, mode, km.lhs)
          item.rec = declared and { kind = "map", name = km.lhs, mode = mode, source = declared } or nil
        end
      end
      item.origin = item.rec and origin_of(item.rec, mode, km.lhs) or source.origin_of_file(file) or "core"
    elseif who == "user" then
      local was = taken or global and defaults[id]
      item.status, item.origin = was and "OVERRIDE" or "USER", "user"
      item.rec, item.was = taken, was and was.desc or nil
    else
      if not taken and not plugins then return end
      item.status, item.origin = taken and "REPLACED" or "PLUGIN", plugin or ""
      item.rec, item.was = taken, taken and taken.desc
    end
    items[#items + 1] = item
  end
  for _, mode in ipairs(MODES) do
    for _, km in ipairs(vim.api.nvim_get_keymap(mode)) do live(km, mode) end
    for _, km in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do live(km, mode) end
  end

  local function deleted(id, lhs, desc, rec)
    if mapped[id] or is_plug(lhs) then return end
    mapped[id] = true
    local mode = id:match("^%S+")
    lhs = require("noethervim.inspect.forms").resolve_lhs(lhs)
    items[#items + 1] = { status = "DELETED", mode = mode, lhs = lhs, desc = desc or "", rec = rec,
      origin = rec and origin_of(rec, mode, lhs) or "" }
  end
  for id, rec in pairs(default.owned.map) do deleted(id_of(id:match("^%S+"), rec.name), rec.name, rec.desc, rec) end
  for id, rec in pairs(yielded) do
    if not rec.off or rec.removed then deleted(id, rec.name, rec.desc, rec) end
  end
  for id, m in pairs(defaults) do deleted(id, m.lhs, m.desc) end
  return items
end

return M
