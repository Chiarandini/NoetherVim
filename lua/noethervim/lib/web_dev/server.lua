--- Which TypeScript server a project gets.
---
--- From version 7 TypeScript is its own language server (`tsc --lsp`) and no
--- longer has what ts_ls drives: ts_ls then falls back to a TypeScript of its
--- own and says so at every start. So a project that has installed 7 or later
--- gets its own, and every other file ts_ls.

local M = {}

--- Whether the TypeScript installed in `root` is its own language server.
---@param root string
---@return boolean
function M.native(root)
  local pkg = require("noethervim.languages.javascript.node").package(root .. "/node_modules/typescript")
  local major = pkg and tonumber(tostring(pkg.version):match("^(%d+)"))
  return major ~= nil and major >= 7
end

--- Set up the servers this bundle enables. nvim-lspconfig has to be loaded.
---@return string[] more  servers to enable besides
function M.setup()
  -- Without this it starts for files in no project that uses it.
  vim.lsp.config("oxlint", { workspace_required = true })

  local classic = vim.lsp.config.ts_ls
  if not (classic and vim.lsp.config.tsc and type(classic.root_dir) == "function") then return {} end
  local root_of = classic.root_dir --[[@as fun(buf: integer, on_dir: fun(root?: string))]]
  ---@param native boolean
  local function only(native)
    return function(buf, on_dir)
      root_of(buf, function(root)
        if M.native(root) == native then on_dir(root) end
      end)
    end
  end
  vim.lsp.config("ts_ls", { root_dir = only(false) })
  vim.lsp.config("tsc", {
    root_dir = only(true),
    cmd = function(dispatchers, config)
      return vim.lsp.rpc.start({ config.root_dir .. "/node_modules/.bin/tsc", "--lsp", "--stdio" }, dispatchers)
    end,
  })
  return { "tsc" }
end

return M
