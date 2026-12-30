--- The compiled PDF as a file: where it is, onto the clipboard (`yP`), and
--- into the system viewer (`:PDF`, Oil's `gP`).

local M = {}

--- The current document's PDF, compiled or not. From VimTeX, which knows the
--- main file and the out_dir: the buffer's own name misses both, and an
--- \input child has no PDF of its own.
---@return string
function M.path()
  if vim.fn.exists("b:vimtex") == 1 then
    local ok, out = pcall(vim.fn.eval, "b:vimtex.compiler.get_file('pdf')")
    if ok and type(out) == "string" and out ~= "" then return out end
  end
  return vim.fn.expand("%:p:r") .. ".pdf"
end

---@param pdf string
function M.open(pdf)
  local _, err = vim.ui.open(pdf)
  if err then vim.notify(err, vim.log.levels.ERROR) end
end

function M.copy()
  local pdf = M.path()
  if vim.fn.filereadable(pdf) == 0 then
    vim.notify("no compiled PDF at " .. pdf .. " (:VimtexCompile builds it)", vim.log.levels.WARN)
    return
  end

  -- Detect OS and build appropriate argv for clipboard copy.
  local os_name = vim.uv.os_uname().sysname
  local argv

  if os_name == 'Linux' then
    -- Try xclip first, then xsel as fallback
    if vim.fn.executable('xclip') == 1 then
      argv = { 'sh', '-c', 'xclip -selection clipboard -t application/pdf < "$1"', 'sh', pdf }
    elseif vim.fn.executable('xsel') == 1 then
      argv = { 'sh', '-c', 'xsel --clipboard --input < "$1"', 'sh', pdf }
    else
      vim.notify('xclip or xsel not found. Please install one of them.', vim.log.levels.ERROR)
      return
    end
  elseif os_name == 'Darwin' then -- macOS
    local script = 'set the clipboard to (read (POSIX file "' .. pdf:gsub('"', '\\"') .. '") as «class PDF »)'
    argv = { 'osascript', '-e', script }
  elseif os_name:match('Windows') then
    -- PowerShell Set-Clipboard -Path puts the file on the clipboard as a file drop;
    -- this pastes into Zotero, email clients, Explorer, etc. as the PDF attachment.
    local ps_path = pdf:gsub("'", "''")
    argv = { 'powershell', '-NoProfile', '-Command', "Set-Clipboard -LiteralPath '" .. ps_path .. "'" }
  else
    vim.notify('Unsupported operating system: ' .. os_name, vim.log.levels.ERROR)
    return
  end

  local obj = vim.system(argv, { text = true }):wait()
  if obj.code == 0 then
    vim.notify('PDF copied to clipboard: ' .. vim.fn.fnamemodify(pdf, ':t'))
  else
    vim.notify('Failed to copy PDF to clipboard: ' .. (obj.stderr or ''), vim.log.levels.ERROR)
  end
end


return M
