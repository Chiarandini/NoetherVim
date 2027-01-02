--- What a program printed: the places an error names, the address a server
--- answers at.

local M = {}

local project = require("noethervim.project")

--- What a program printed, without what only a terminal reads: colors, and
--- the progress some report to it.
---@param line string
---@return string
function M.plain(line)
  return (line:gsub("\27%][^\7\27]*[\7\27]\\?", ""):gsub("\27%[[%d;?]*%a", ""):gsub("\27[^%[%]]", ""):gsub("\r", ""))
end

--- The places a failed run names, as quickfix items, and the one to go to.
---@param lines string[]  what it printed
---@param ft string
---@param cwd string
---@param root? string  places outside it are the libraries'
---@return table[] items, integer? first
function M.errors(lines, ft, cwd, root)
  local lang = require("noethervim.language").get(ft)
  if not (lang and lang.errors) then return {} end
  lines = vim.tbl_map(M.plain, lines)
  local back = vim.fn.chdir(cwd)
  local found = vim.fn.getqflist({ lines = lines, efm = lang.errors }).items or {}
  if back ~= "" then vim.fn.chdir(back) end
  root = vim.fs.normalize(vim.uv.fs_realpath(root or cwd) or root or cwd)
  -- A trace names places; what went wrong is a line of its own.
  local said = lang.error_says and ("\n" .. table.concat(lines, "\n") .. "\n"):match(lang.error_says) or ""
  local items, first = {}, nil
  for _, item in ipairs(found) do
    local name = item.valid == 1 and item.bufnr > 0 and vim.api.nvim_buf_get_name(item.bufnr) or ""
    local real = name ~= "" and vim.uv.fs_realpath(name)
    if real then
      if vim.trim(item.text or "") == "" then item.text = vim.trim(said) end
      items[#items + 1] = item
      local own = vim.fs.relpath(root, real)
      if own and not project.library("/" .. own) and (lang.error_last or not first) then
        first = #items
      end
    end
  end
  return items, first
end

--- The address in a program's output: `http://localhost:5174`.
---@param lines string[]
---@return string?
function M.address_in(lines)
  for _, line in ipairs(lines) do
    -- Vite prints the port in bold.
    local plain = M.plain(line)
    local url = plain:match("https?://localhost:%d+") or plain:match("https?://127%.0%.0%.1:%d+")
    if url then return url end
  end
end

return M
