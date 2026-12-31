--- Why the current buffer cannot be edited, and what to do instead.
---
--- Neovim keeps no reason for a locked buffer, only 'modifiable',
--- 'readonly' and 'buftype', so the reason is read off where the file is and
--- whether you may write to it. The statusline's padlock and `<CR>` in one of
--- NoetherVim's own files open the same menu, and the winbar over such a file
--- (lib/statusline/winbar.lua) offers the same actions.

local M = {}

-- ── NoetherVim's own files ──────────────────────────────────────

--- Note on buffer `buf` which of NoetherVim's files it shows, when there is
--- something of yours to do about it: `{ bundle = "<category>.<name>" }`,
--- `{ template = <where it goes> }` or `{ yours = <your file for it> }`.
--- Settled once, when the file is read, since the bar asks on every redraw.
---@param buf integer
---@param file string
---@return boolean
function M.mark(buf, file)
  local ui = require("noethervim.inspect.ui")
  local rel = ui.relative(file)
  if not rel then return false end
  local category, name = rel:match("^lua/noethervim/bundles/([^/]+)/([^/]+)%.lua$")
  local source
  if category then
    source = { bundle = category .. "." .. name }
  else
    local dest = require("noethervim.inspect.templates").dest(rel)
    local yours = ui.map_to_user_path(file)
    source = dest and { template = dest } or yours and { yours = yours }
  end
  if not source then return false end
  vim.b[buf].noethervim_source = source
  return true
end

local written = { stamp = nil, lines = {} }

--- init.lua's lines, read again only once the file has changed: the bar asks
--- on every redraw.
---@return string[]
local function init_lines()
  local path = require("noethervim.catalog.toggle").init_lua_path()
  local st = vim.uv.fs_stat(path)
  local stamp = st and ("%d.%d.%d"):format(st.mtime.sec, st.mtime.nsec, st.size) or ""
  if stamp ~= written.stamp then
    written = { stamp = stamp, lines = st and vim.fn.readfile(path) or {} }
  end
  return written.lines
end

---@class noethervim.SourceAction
---@field key   string
---@field label string
---@field run   fun()

---@class noethervim.Source
---@field what    string    what the file is
---@field state   string    for a bundle: "on", "off", or what a restart will make it
---@field hl      string    a palette colour for `state`
---@field about   string    a line more, for the menu
---@field actions noethervim.SourceAction[]

local function shown(path) return vim.fn.fnamemodify(path, ":~") end
local function edit(path) return function() vim.cmd("vsplit " .. vim.fn.fnameescape(path)) end end
local function override() require("noethervim.inspect.override").override() end

--- The file of NoetherVim's in the current buffer and what can be done with
--- it, or nil for any other file.
---@return noethervim.Source?
function M.source()
  local source = vim.b.noethervim_source
  if not source then return nil end

  if source.bundle then
    local category, name = source.bundle:match("^([^.]+)%.(.+)$")
    local toggle = require("noethervim.catalog.toggle")
    local module = toggle.module_path(category, name)
    local running = require("noethervim.catalog.meta").enabled()[source.bundle] or false
    -- Imported from a file under lua/plugins/, a bundle runs without a line
    -- in init.lua; commented out there, it stops at the next start.
    local on = toggle.find_active_import(init_lines(), module) ~= nil
      or running and not toggle.find_commented_import(init_lines(), module)
    local yours = vim.fn.stdpath("config") .. "/lua/plugins/" .. name .. ".lua"
    local has = vim.uv.fs_stat(yours) ~= nil
    return {
      what = "Bundle " .. name,
      state = (on and "on" or "off") .. (on ~= running and " after a restart" or ""),
      hl = on and "green" or "yellow",
      about = has and "Your override: " .. shown(yours) or "Nothing of yours overrides it.",
      actions = {
        { key = "e", label = on and "Disable" or "Enable",
          run = function() toggle[on and "disable" or "enable"](category, name) end },
        { key = "o", label = has and "Open your override" or "Override", run = override },
      },
    }
  end

  if source.template then
    local has = vim.uv.fs_stat(source.template) ~= nil
    local path = vim.api.nvim_buf_get_name(0)
    return {
      what = "Template for " .. shown(source.template),
      state = has and "you have one" or "not written yet",
      hl = has and "green" or "yellow",
      about = has and "You have that file already." or "You do not have that file yet.",
      actions = { has and { key = "o", label = "Open yours", run = edit(source.template) }
        or { key = "w", label = "Write it", run = function()
          require("noethervim.inspect.templates").write(path, source.template)
        end } },
    }
  end

  return {
    what = "NoetherVim's " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t"),
    state = "read-only",
    hl = "light_red", -- the padlock's
    about = "What you change goes in " .. shown(source.yours),
    actions = { { key = "o", label = "Change it in your config", run = override } },
  }
end

-- ── The menu ────────────────────────────────────────────────────

--- What to say about the current buffer, and the keys to offer.
---@return string[] lines, table<string, fun()> actions
local function reason()
  local source = M.source()
  if source then
    local keys, actions = {}, {}
    for i, a in ipairs(source.actions) do
      keys[i] = ("[%s] %s"):format(a.key:upper(), a.label)
      actions[a.key] = a.run
    end
    return {
      (" %s%s "):format(source.what, ": " .. source.state),
      (" %s "):format(source.about),
      " This is NoetherVim's copy, which an update replaces. ",
      (" %s   [C]ancel "):format(table.concat(keys, "   ")),
    }, actions
  end

  local path = vim.api.nvim_buf_get_name(0)
  if vim.bo.buftype ~= "" or path == "" or not vim.uv.fs_stat(path) then
    return { " Editing is switched off in this buffer, and it has no file. ", " [C]ancel " }, {}
  end

  local ui = require("noethervim.inspect.ui")
  if ui.relative(path) then
    return {
      " This is NoetherVim's copy, which an update replaces. ",
      " Settings go in lua/config.lua: :help noethervim-user-config ",
      " [C]ancel ",
    }, {}
  end

  local real = vim.uv.fs_realpath(path) or path
  local ok, lazy = pcall(require, "lazy.core.config")
  local plugins = ok and lazy.options and vim.uv.fs_realpath(lazy.options.root)
  if plugins and vim.startswith(real, plugins .. "/") then
    return {
      (" This file belongs to %s, and an update replaces it. "):format(real:sub(#plugins + 2):match("^[^/]+")),
      " Change the plugin through its `opts`, in lua/plugins/. ",
      " [C]ancel ",
    }, {}
  end

  if vim.fn.filewritable(path) == 0 then
    return { " You do not have permission to write this file. ", " [C]ancel " }, {}
  end
  return { " This file was opened read-only. You may write to it. ", " [E]dit it   [C]ancel " }, {
    e = function()
      vim.bo.readonly = false
      vim.bo.modifiable = true
    end,
  }
end

--- Say why the current buffer is locked and offer what can be done.
---@param opts? noethervim.PopupOpts
function M.menu(opts)
  local lines, actions = reason()
  require("noethervim.util.popup").open(lines, actions, opts)
end

return M
