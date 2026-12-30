--- The user layer: your `lua/{options,keymaps,autocmds,highlights}.lua`.
---
--- Sourced from `after/plugin/noethervim.lua`, so they run once every start
--- plugin has been configured, and before your own `after/plugin/` files.
--- Sourced, not required: each keeps its own script id, so `:verbose set`
--- names your file and NoetherVim's later writes can tell your values from
--- its own. Nothing runs under NOETHERVIM_NO_USER.

local M = {}

M.FILES = { "options", "keymaps", "autocmds", "highlights" }

local paths = {} ---@type table<string, true>
local ran = false

local function real(path)
  return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
end

--- The window your files run in. On a launch that installs plugins, the
--- current window is lazy.nvim's float, and a window option set there would
--- miss the window your first file opens in.
---@return integer
local function first_window()
  local cur = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(cur).relative == "" then return cur end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative == "" then return win end
  end
  return cur
end

local function source_files()
  local nv = require("noethervim")
  local dir = require("noethervim.config").user_dir()
  if not dir then return end
  for _, name in ipairs(M.FILES) do
    local path = dir .. "/lua/" .. name .. ".lua"
    if vim.uv.fs_stat(path) then
      paths[real(path)] = true
      local ok, err = pcall(vim.cmd.source, vim.fn.fnameescape(path))
      if ok then
        table.insert(nv._user_modules, name)
      else
        vim.notify("lua/" .. name .. ".lua: " .. tostring(err), vim.log.levels.WARN)
      end
    end
  end
end

--- What to say when files are still in lua/user/, where nothing has read
--- them since 2026-12-19 and nothing else would tell: the specs beside them
--- may go on loading through an old import in init.lua.
---@return string?
function M.unread()
  local dir = require("noethervim.config").user_dir()
  if not dir or not vim.uv.fs_stat(dir .. "/lua/user") then return end
  local left = {}
  for _, name in ipairs({ "config", unpack(M.FILES) }) do
    if vim.uv.fs_stat(dir .. "/lua/user/" .. name .. ".lua") and not vim.uv.fs_stat(dir .. "/lua/" .. name .. ".lua") then
      left[#left + 1] = name .. ".lua"
    end
  end
  if #left == 0 then return end
  return ("lua/user/ is no longer read, so these do nothing: %s. Move everything in it up to lua/, and in init.lua "
    .. "change `lua/user/plugins` to `lua/plugins` and `user.plugins` to `plugins` (NEWS.md, 2026-12-19)")
    :format(table.concat(left, ", "))
end

function M.run()
  if ran then return end
  ran = true
  local unread = M.unread()
  if unread then vim.notify(unread, vim.log.levels.WARN) end
  local win = first_window()
  if win == vim.api.nvim_get_current_win() then return source_files() end
  vim.api.nvim_win_call(win, source_files)
end

local roots = {} ---@type table<string, string[]>

--- The real directories your config directory is made of: itself, and
--- where each of its symlinked entries leads. A config that links `lua/` in
--- from another directory keeps its files there, so their real paths are
--- outside the directory itself.
---@param dir string
---@return string[]
local function config_roots(dir)
  if roots[dir] then return roots[dir] end
  local list = { real(dir) }
  -- A link leading to (or above) where plugins or Neovim live would make
  -- their files yours.
  local others = { real(vim.fn.stdpath("data")), vim.env.VIMRUNTIME and real(vim.env.VIMRUNTIME) or nil }
  for name, kind in vim.fs.dir(dir) do
    if kind == "link" then
      local target = real(dir .. "/" .. name)
      local covers = false
      for _, other in ipairs(others) do
        if other == target or vim.startswith(other, target .. "/") then covers = true end
      end
      if not covers and vim.fn.isdirectory(target) == 1 then table.insert(list, target) end
    end
  end
  roots[dir] = list
  return list
end

--- Whether `path` is a file of your config directory (through its
--- symlinked entries too), `init.lua` left out unless `with_init`.
---@param path string
---@param with_init? boolean
---@return boolean
function M.in_config(path, with_init)
  local dir = require("noethervim.config").user_dir()
  if not dir then return false end
  local p = real(path)
  if paths[p] then return true end
  if not with_init and p == real(dir .. "/init.lua") then return false end
  for _, root in ipairs(config_roots(dir)) do
    if vim.startswith(p, root .. "/") then return true end
  end
  return false
end

--- Whether the script `sid` is one of yours: a hook file above, or any file
--- in your config directory but `init.lua` (whose id NoetherVim's start
--- plugins share while lazy.nvim configures them).
---@param sid integer
---@return boolean
function M.is_yours(sid)
  if not sid or sid <= 0 then return false end
  local info = vim.fn.getscriptinfo({ sid = sid })[1]
  return info ~= nil and M.in_config(info.name)
end

--- Whether your config made the mapping `m` (a maparg() or
--- nvim_get_keymap() dict), in `mode` (`m.mode` by default). Narrower than
--- the "yours" of noethervim.default, which counts any source that is not
--- NoetherVim or Neovim, another plugin included: your config made it when
---   - one of your scripts did (`is_yours`)
---   - it runs a Lua function written in your config, `init.lua` included:
---     where a function is written says whose it is, where its script id
---     (`init.lua`'s for anything lazy.nvim sets up at startup, none for a
---     `vim.schedule`d map) cannot
---   - a lazy.nvim `keys` list declares it, which only your specs have
---     (lint-layers' KEYS rule keeps them out of NoetherVim's)
--- A string mapping made from `init.lua` itself is none of these: its only
--- mark is the script id plugins set up at startup share.
---@param m table
---@param mode? string
---@return boolean
function M.made_by_config(m, mode)
  if M.is_yours(m.sid) then return true end
  if not require("noethervim.config").user_dir() then return false end
  if m.callback then
    local info = debug.getinfo(m.callback, "S")
    if info and info.source:sub(1, 1) == "@" and M.in_config(info.source:sub(2), true) then return true end
  end
  local lhs = m.lhs or m.lhsraw
  for _, s in ipairs(require("noethervim.util").lazy_keys(lhs, mode or m.mode)) do
    if s.key.rhs ~= false then return true end
  end
  return false
end

local plugin_dirs ---@type { [1]: string, [2]: string }[]?

--- The lazy.nvim plugin whose directory holds `path`, or nil: one in
--- lazy.nvim's root, or one it loads from a directory of its own (`dir`,
--- `dev`).
---@param path string
---@return string?
function M.plugin_of(path)
  if not plugin_dirs then
    plugin_dirs = {}
    for name, plugin in pairs(require("lazy.core.config").plugins) do
      if plugin.dir then table.insert(plugin_dirs, { name, real(plugin.dir) }) end
    end
  end
  local p = real(path)
  for _, d in ipairs(plugin_dirs) do
    if vim.startswith(p, d[2] .. "/") then return d[1] end
  end
end

return M
