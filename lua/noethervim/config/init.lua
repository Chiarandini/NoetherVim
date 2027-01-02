--- The one place NoetherVim reads your configuration.
---
--- `get()` returns the table `lua/config.lua` returns, read once, or an
--- empty table when the file is missing or the user layer is off. The layer
--- is off under `NOETHERVIM_NO_USER=1` or `vim.g.noethervim_no_user`: then
--- nothing of yours is read, and `user_dir()` is nil, so your snippets,
--- preamble templates and spellfile stay out of the session too.

local M = {}

--- True when the user layer is switched off for this session.
---@return boolean
function M.user_off()
  return (vim.env.NOETHERVIM_NO_USER or vim.g.noethervim_no_user) and true or false
end

--- Your config directory, or nil when the user layer is off.
---@return string?
function M.user_dir()
  if M.user_off() then return nil end
  return vim.fn.stdpath("config")
end

--- True when `lsp = { [name] = false }` in lua/config.lua drops
--- NoetherVim's settings for server `name` (after/lsp/<name>.lua).
---@param name string
---@return boolean
function M.lsp_off(name)
  local lsp = M.get().lsp
  return type(lsp) == "table" and lsp[name] == false
end

local cache ---@type noethervim.UserConfig?
local type_errors = {} ---@type string[]

--- Remove the value at dotted `path` from `cfg`.
local function drop(cfg, path)
  local parts = vim.split(path, ".", { plain = true })
  local t = cfg
  for i = 1, #parts - 1 do
    t = type(t) == "table" and t[parts[i]] or nil
  end
  if type(t) == "table" then t[parts[#parts]] = nil end
end

--- `lua/config.lua`, or `{}`. A value of the wrong type is left out, so
--- the session runs on the default rather than on a value it cannot use;
--- `validate()` still names it.
---
--- Read by path, not required: `config` is a common module name, and
--- require() would take a plugin's lua/config.lua for yours when you have
--- none. NoetherVim claims no module name of yours this way.
---@return noethervim.UserConfig
function M.get()
  if cache then return cache end
  cache = {}
  local dir = M.user_dir()
  if not dir then return cache end
  local path = dir .. "/lua/config.lua"
  if not vim.uv.fs_stat(path) then return cache end
  local chunk, err = loadfile(path)
  local ok, loaded = false, err
  if chunk then ok, loaded = pcall(chunk) end
  if ok and type(loaded) == "table" then
    cache = vim.deepcopy(loaded)
    type_errors = require("noethervim.config.validate").validate_types(cache)
    for _, e in ipairs(type_errors) do
      local field = e:match("^config%.([^:]+):")
      if field then drop(cache, field) end
    end
  elseif ok and loaded ~= nil then
    vim.notify("lua/config.lua: expected a table, got " .. type(loaded), vim.log.levels.WARN)
  elseif not ok then
    vim.notify("lua/config.lua: " .. tostring(loaded), vim.log.levels.WARN)
  end
  return cache
end

---@param ft string
---@return string? path  of `lua/languages/<ft>.lua`, when there is one
---@return uv.fs_stat.result? stat
local function language_path(ft)
  local dir = M.user_dir()
  local path = dir and not ft:find("/", 1, true) and ("%s/lua/languages/%s.lua"):format(dir, ft)
  local stat = path and vim.uv.fs_stat(path)
  if stat then return path --[[@as string]], stat end
end

--- What `lua/languages/<ft>.lua` returns, read by path like lua/config.lua;
--- nil without one, and why when it cannot be read.
---@param ft string
---@return any language, string? why
function M.language(ft)
  local path = language_path(ft)
  if not path then return nil end
  local chunk, why = loadfile(path)
  if not chunk then return nil, tostring(why) end
  local ok, value = pcall(chunk)
  if not ok then return nil, tostring(value) end
  -- Not nil, which says there is no file.
  if value == nil then return false end
  return value
end

--- Changes when that file does.
---@param ft string
---@return string
function M.language_stamp(ft)
  local _, stat = language_path(ft)
  return stat and ("%d.%d:%d"):format(stat.mtime.sec, stat.mtime.nsec, stat.size) or "-"
end

--- The filetypes you describe a language for.
---@return string[]
function M.languages()
  local dir, fts = M.user_dir(), {}
  for name, kind in dir and vim.fs.dir(dir .. "/lua/languages") or function() end do
    if kind ~= "directory" and name:find("%.lua$") then fts[#fts + 1] = (name:gsub("%.lua$", "")) end
  end
  return fts
end

--- What is wrong in `lua/config.lua`: type errors, one message per
--- bad field (each left out of `get()`), and the keys nothing reads (dotted
--- when nested).
---@return string[] errors, string[] unknowns
function M.validate()
  local errors, unknowns = require("noethervim.config.validate").validate_user_config(M.get())
  local all, seen = {}, {}
  for _, err in ipairs(vim.list_extend(vim.list_slice(type_errors), errors)) do
    if not seen[err] then
      seen[err] = true
      table.insert(all, err)
    end
  end
  return all, unknowns
end

--- Take the config directory and its after/ off 'runtimepath', so Neovim
--- sources none of your plugin/, after/, ftplugin/ or colors/ files.
--- Runs while lazy.nvim reads specs, after its 'runtimepath' reset.
function M.prune_rtp()
  local function real(p) return vim.fs.normalize(vim.uv.fs_realpath(p) or p) end
  local cfg = real(vim.fn.stdpath("config"))
  local kept = {}
  for _, path in ipairs(vim.opt.rtp:get()) do
    local r = real(path)
    if r ~= cfg and r ~= cfg .. "/after" then table.insert(kept, path) end
  end
  vim.opt.rtp = kept
end

return M
