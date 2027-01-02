--- What NoetherVim knows of rust-analyzer: whether it runs, and where it is.

local M = {}

--- Whether rust-analyzer runs, asked once. rustup puts a `rust-analyzer` on
--- PATH whether or not the component behind it is installed.
---@param done fun(fine: boolean)
function M.analyzer(done)
  if M._analyzer ~= nil then return done(M._analyzer) end
  if vim.fn.executable("rust-analyzer") ~= 1 then return done(false) end
  vim.system({ "rust-analyzer", "--version" }, { text = true }, vim.schedule_wrap(function(r)
    -- Not remembered when missing: it may be installed any moment.
    if r.code == 0 then M._analyzer = true end
    done(r.code == 0)
  end))
end

--- rust-analyzer as rustup has it, where it is installed and not on PATH:
--- adding the component again only answers that it is up to date.
---@return string? how
function M.off_path()
  if vim.fn.executable("rust-analyzer") == 1 then return nil end
  local there = require("noethervim.language").version({ "rustup", "which", "rust-analyzer" })
  if not there then return nil end
  local bin = vim.fs.normalize((vim.env.CARGO_HOME or "~/.cargo") .. "/bin")
  if not vim.uv.fs_stat(bin .. "/rust-analyzer") then bin = vim.fs.dirname(there) end
  return ("rust-analyzer is installed, but not on PATH. Add %s to PATH and restart Neovim."):format(vim.fn.fnamemodify(bin, ":~"))
end

M.ANALYZER = "rust-analyzer, the Rust language server, is not installed: `rustup component add rust-analyzer`"

return M
