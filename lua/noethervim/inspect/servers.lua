--- Whether the program of a language server is there, for the language card
--- and :checkhealth.

local M = {}

--- The Mason package of a server, by the name lspconfig gives it.
---@param name string
---@return table?  a mason.nvim Package
local function package_of(name)
  local ok, mappings = pcall(function() return require("mason-lspconfig").get_mappings().lspconfig_to_package end)
  if not (ok and mappings[name]) then return nil end
  local found, pkg = pcall(require("mason-registry").get_package, mappings[name])
  return found and pkg or nil
end

---@param name string
---@return boolean? present  nil when there is no telling
function M.present(name)
  local cmd = (vim.lsp.config[name] or {}).cmd
  if type(cmd) == "table" then return vim.fn.executable(cmd[1]) == 1 end
  -- A function starts it, and may take the project's own copy.
  local pkg = package_of(name)
  if not pkg then return nil end
  return pkg:is_installed()
    or vim.iter(pkg.spec.bin or {}):any(function(bin) return vim.fn.executable(bin) == 1 end)
end

---@param name string
---@return boolean
function M.installing(name)
  local pkg = package_of(name)
  return pkg ~= nil and pkg:is_installing()
end

--- Of several servers that are not there, the ones a bundle or you asked
--- for. The others are a choice: a project may use biome.
---@param names string[]
---@return string[]
function M.wanted(names)
  local asked = require("noethervim.util.mason_install").servers
  local wanted = vim.tbl_filter(function(name) return asked[name] == true end, names)
  return #wanted > 0 and wanted or names
end

---@param name string
---@return boolean
function M.failed(name)
  local pkg = package_of(name)
  return require("noethervim.util.mason_install").failed(pkg and pkg.name or name)
end

return M
