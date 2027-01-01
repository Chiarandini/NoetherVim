--- rust-analyzer for a .rs file in no Cargo project.
---
--- rustaceanvim keeps one server for everything. Started for a loose file, that
--- server runs `cargo check` on it, which needs a nightly compiler and answers
--- with pages of errors, and it then also serves any project opened later,
--- without loading it. So loose files get a server of their own.

local M = {}

local NAME = "rust-analyzer-file"

local function project(path)
  return vim.fs.root(path, { "Cargo.toml", "rust-project.json" }) ~= nil
end

--- A file of the standard library or of a dependency, reached from a project.
--- rustaceanvim gives it the project's server.
local function dependency(path)
  local home = vim.env.HOME or ""
  for _, dir in ipairs({ vim.env.CARGO_HOME or home .. "/.cargo", vim.env.RUSTUP_HOME or home .. "/.rustup" }) do
    if vim.fs.relpath(dir, path) then return true end
  end
  return false
end

local function start(buf, path)
  local server = require("rustaceanvim.config.internal").server
  local settings = vim.tbl_deep_extend("force", vim.deepcopy(server.default_settings or {}),
    { ["rust-analyzer"] = { checkOnSave = false, detachedFiles = { path } } })
  vim.lsp.start({
    name = NAME,
    cmd = type(server.cmd) == "function" and server.cmd() or server.cmd,
    root_dir = vim.fs.dirname(path),
    capabilities = server.capabilities,
    on_attach = server.on_attach,
    settings = settings,
    init_options = settings["rust-analyzer"],
  }, { bufnr = buf, reuse_client = function() return false end })
end

--- rustaceanvim's `server.auto_attach`, after its own: whether it starts its
--- server for this buffer. Where it should not, the loose one is started.
---@param buf integer
---@return boolean
function M.attach(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  local own = vim.lsp.get_clients({ bufnr = buf, name = NAME })
  if project(path) or dependency(path) then
    for _, client in ipairs(own) do client:stop() end
    return true
  end
  if #own > 0 then return false end
  start(buf, path)
  -- `cargo init` in a terminal makes this a project while the file is open.
  vim.api.nvim_create_autocmd("BufEnter", { buffer = buf,
    group = vim.api.nvim_create_augroup("noethervim_rust_loose_" .. buf, {}),
    callback = function()
      if not project(path) then return end
      M.attach(buf)
      require("rustaceanvim.lsp").start(buf)
      return true
    end })
  return false
end

return M
