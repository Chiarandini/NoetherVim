--- The language servers enabled, and Mason.

local h = vim.health

-- ── LSP servers ──────────────────────────────────────────────────────
local function servers()
  -- The servers NoetherVim enables, which of those have their program, and
  -- which are switched off. Core enables servers it does not install, for a
  -- reader who has them, so a missing one is no warning.
  h.start("LSP servers")
  local ok_plugin, lspconfig = pcall(function()
    return require("lazy.core.config").plugins["nvim-lspconfig"]
  end)
  local servers = ok_plugin and lspconfig
    and require("lazy.core.plugin").values(lspconfig, "opts", false).servers or {}
  local present = require("noethervim.inspect.servers").present
  local on, absent, off = {}, {}, {}
  for _, name in ipairs(servers) do
    table.insert(not vim.lsp.is_enabled(name) and off or present(name) == false and absent or on, name)
  end
  table.sort(on)
  table.sort(absent)
  table.sort(off)
  if #on > 0 then
    h.ok(("Ready (%d): %s"):format(#on, table.concat(on, ", ")))
  end
  if #absent > 0 then
    h.info(("Not installed, and started once they are: %s\n"
      .. "A language's bundle installs its own; :Mason has the others."):format(table.concat(absent, ", ")))
  end
  if #off > 0 then
    h.info("Switched off: " .. table.concat(off, ", "))
  end
  local dropped = {}
  local lsp_cfg = require("noethervim.config").get().lsp
  for name, v in pairs(type(lsp_cfg) == "table" and lsp_cfg or {}) do
    if v == false then table.insert(dropped, name) end
  end
  if #dropped > 0 then
    table.sort(dropped)
    h.info("NoetherVim's settings dropped (config.lua lsp): " .. table.concat(dropped, ", "))
  end
  if pcall(require, "mason") then
    h.ok("mason.nvim loaded -- run :Mason to inspect installation status")
  else
    h.info("mason.nvim not loaded -- install LSP binaries manually or via :Mason")
  end
end

local M = {}

function M.check()
  servers()
end

return M
