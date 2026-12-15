--- What a tex or bib buffer drops when its filetype changes.
---
--- VimTeX maps its keys in each tex and bib buffer it starts (`ac` a
--- command, `]]`, `<LocalLeader>ll`, its insert-mode maps) and never removes
--- them, so a buffer set to another filetype kept them: they held keys the
--- new filetype's plugins and NoetherVim's text objects decline to take.
--- NoetherVim's own `:PDF` stayed the same way. Both go through
--- b:undo_ftplugin, which Vim runs before the new filetype's plugins load.
--- Set back to tex, the buffer gets them again: VimTeX's ftplugin runs anew
--- and maps every key that is missing, and `:PDF` is made on FileType.
---
--- FileType also fires with the filetype unchanged (`:edit`), and then
--- nothing goes: a VimTeX that undoes itself (lervag/vimtex, `fix: undo the
--- buffer setup when the filetype changes`) keeps its keys then and does
--- not map them again.
local M = {}

local MODES = { "n", "x", "s", "o", "i", "c", "t" }

---@param path string
local function real(path)
  return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
end

--- VimTeX's directory, found by its own file on the runtimepath rather than
--- its lazy.nvim name, which a spec may change.
local root ---@type string|false|nil
local seen = {} ---@type table<integer, boolean>

--- Whether the script `sid` is one of VimTeX's; asked once per script.
---@param sid integer
---@return boolean
local function vimtex_script(sid)
  if not sid or sid <= 0 then return false end
  if seen[sid] ~= nil then return seen[sid] end
  if root == nil then
    local file = vim.api.nvim_get_runtime_file("autoload/vimtex.vim", false)[1]
    root = file and real(vim.fs.dirname(vim.fs.dirname(file))) or false
  end
  local info = root and vim.fn.getscriptinfo({ sid = sid })[1]
  seen[sid] = info and vim.startswith(real(info.name), root .. "/") or false
  return seen[sid]
end

--- Remove the current buffer's VimTeX mappings and NoetherVim's `:PDF`,
--- unless its filetype is still `filetype`. Run by b:undo_ftplugin, once
--- the new filetype is set.
---@param filetype string the filetype it was armed for
function M.leave(filetype)
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].filetype == filetype then return end
  for _, mode in ipairs(MODES) do
    for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      if vimtex_script(m.sid) then pcall(vim.api.nvim_buf_del_keymap, buf, mode, m.lhs) end
    end
  end
  -- VimTeX's record of the insert-mode maps it made in this buffer. It skips
  -- a map listed there, so with the maps gone and the list kept, a buffer
  -- set back to tex came back without them.
  vim.b[buf].vimtex_imaps = nil
  -- Only a :PDF NoetherVim made; one of yours stays.
  if vim.b[buf].noethervim_pdf_command then
    pcall(vim.api.nvim_buf_del_user_command, buf, "PDF")
    vim.b[buf].noethervim_pdf_command = nil
  end
end

--- Have `buf` drop these when its filetype changes.
---@param buf integer
function M.arm(buf)
  local ft = vim.bo[buf].filetype
  require("noethervim.util").undo_ftplugin(buf,
    ([[exe 'lua require("noethervim.lib.latex.leave").leave("%s")']]):format(ft))
end

return M
