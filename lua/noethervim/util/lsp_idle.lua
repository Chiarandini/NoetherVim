--- A language server that is not installed stays idle, without a word.
---
--- Neovim does that itself for a server whose `cmd` is a list: it looks for the
--- program first. nvim-lspconfig gives more and more servers a function, which
--- picks the project's own copy, and such a server is started blindly: every
--- file of its language then brought an error about a program nobody asked for.

local M = {}

--- The program a `cmd` function would start in `root`; nil when it does not
--- start one this way (it connects to a port, say).
---@param cmd function
---@param config vim.lsp.Config
---@param root? string
---@return string?
local function program(cmd, config, root)
  local start, asked = vim.lsp.rpc.start, nil
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.lsp.rpc.start = function(words) asked = words[1] error("only asking") end
  pcall(cmd, {}, vim.tbl_extend("force", config, { root_dir = root }))
  vim.lsp.rpc.start = start
  return asked
end

---@param name string
local function guard(name)
  local config = vim.lsp.config[name]
  if not config then return end
  local cmd = config.cmd
  if type(cmd) ~= "function" then return end
  local root, markers = config.root_dir, config.root_markers
  vim.lsp.config(name, { root_dir = function(buf, on_dir)
    local function go(dir)
      local exe = program(cmd, config, dir)
      if not exe or vim.fn.executable(exe) == 1 then on_dir(dir) end
    end
    if type(root) == "function" then return root(buf, go) end
    go(root or markers and vim.fs.root(buf, markers) or nil)
  end })
end

--- Guard `names`, each when the first file it is for is opened: reading all
--- the configurations at startup would cost more than the servers do.
---@param names string[]
function M.setup(names)
  local pending = vim.list_slice(names)
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("noethervim_lsp_idle", { clear = true }),
    desc = "noethervim: keep a server that is not installed quiet",
    callback = function()
      for _, name in ipairs(pending) do guard(name) end
      return true
    end,
  })
end

return M
