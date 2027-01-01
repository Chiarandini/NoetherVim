--- Which formatter a Python file gets: ruff, or black where the project asks
--- for it.

local M = {}

local asked = false

---@param buf integer
---@return string[] conform formatter names
function M.formatters(buf)
  local project = require("noethervim.project")
  local root = project.up(vim.api.nvim_buf_get_name(buf), { "pyproject.toml" })
  local toml = root and project.read(root .. "/pyproject.toml") or ""
  if not ("\n" .. toml):find("\n%s*%[tool%.black%]") then return { "ruff_format" } end
  if require("conform").get_formatter_info("black", buf).available then return { "black" } end
  if not asked then
    asked = true
    require("noethervim.util.mason_install").ensure({ "black" })
    vim.notify("This project formats with black, which is being installed. Until then ruff formats, which writes "
      .. "nearly the same.")
  end
  return { "ruff_format" }
end

return M
