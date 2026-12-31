--- The tab pages as a list: what each is called, a menu of them to click
--- in, and what the tab bar and SearchLeader+fT both show.

local M = {}

--- The project a tab's focused file belongs to (nil outside one), and the
--- file's name.
---@param tabpage integer
---@return string? project, string filename
function M.name(tabpage)
  local path = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(vim.api.nvim_tabpage_get_win(tabpage)))
  if path == "" then return nil, "[No Name]" end
  local tail = vim.fn.fnamemodify(path, ":t")
  local ok, expanded = pcall(vim.fn.expand, path)
  if not ok or expanded == "" then return nil, tail end
  local root = require("noethervim.util").cached_git_root(vim.fn.fnamemodify(expanded --[[@as string]], ":h"))
  if root == "" then return nil, tail end
  return root:match("[^/]+$") or root, tail
end

--- Whether any buffer visible in a tab has unsaved changes.
---@param tabpage integer
---@return boolean
function M.modified(tabpage)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].modified then return true end
  end
  return false
end

---@class noethervim.TabItem
---@field nr       integer
---@field tabpage  integer
---@field label    string   as the tab bar has it: `project: file`
---@field current  boolean
---@field modified boolean

--- Every tab, in order.
---@return noethervim.TabItem[]
function M.list()
  local current = vim.api.nvim_get_current_tabpage()
  local out = {}
  for nr, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
    local project, file = M.name(tabpage)
    out[nr] = {
      nr = nr,
      tabpage = tabpage,
      label = project and (project .. ": " .. file) or file,
      current = tabpage == current,
      modified = M.modified(tabpage),
    }
  end
  return out
end

--- Go to a tab, which may have been closed since it was listed. Scheduled,
--- since the menu's choice runs inside the window it was opened from, and
--- leaving that window goes back to the tab it was opened in.
---@param tabpage integer
function M.go(tabpage)
  vim.schedule(function()
    if vim.api.nvim_tabpage_is_valid(tabpage) then vim.api.nvim_set_current_tabpage(tabpage) end
  end)
end

local MENU = "]NoetherVimTabs"

--- Tabs `lo` to `hi` in a menu at the mouse. Neovim's own popup menu: the
--- entry under the mouse is highlighted, and a click or <CR> takes it.
---@param lo? integer
---@param hi? integer
function M.menu(lo, hi)
  local items = M.list()
  -- `aunmenu` leaves the terminal-mode half, and with it the entry.
  vim.cmd("silent! aunmenu " .. MENU)
  vim.cmd("silent! tlunmenu " .. MENU)
  local width = 0
  for nr = lo or 1, math.min(hi or #items, #items) do
    local tab = items[nr]
    local text = ("%s%d  %s%s"):format(tab.current and "▸ " or "  ", nr, tab.label, tab.modified and " ●" or "")
    width = math.max(width, vim.fn.strdisplaywidth(text))
    -- A menu name is parsed: these end it, split it, or mark a shortcut.
    text = text:gsub("[\\ .|]", "\\%0"):gsub("&", "&&"):gsub("<", "<lt>")
    local go = ("<Cmd>lua require('noethervim.tabs').go(%d)<CR>"):format(tab.tabpage)
    vim.cmd(("anoremenu %s.%s %s"):format(MENU, text, go))
    vim.cmd(("tlnoremenu %s.%s %s"):format(MENU, text, go))
  end
  -- At the mouse, the menu would cut its entries short near the right edge
  -- rather than move left. `:popup` can also open at the cursor, so it gets
  -- the cursor of an unseen window, in the last column with room for them.
  local mouse = vim.fn.getmousepos()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  -- The menu reads its keys through the mappings in force, and `j` or
  -- `<Down>` mapped to anything else closes it.
  for _, key in ipairs({ "j", "k", "<Down>", "<Up>", "<CR>", "<Esc>" }) do
    vim.keymap.set("n", key, key, { buf = buf, nowait = true })
  end
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor", style = "minimal", focusable = false, hide = true, noautocmd = true,
    width = 1, height = 1,
    row = math.max(mouse.screenrow - 1, 0),
    col = math.max(math.min(mouse.screencol - 1, vim.o.columns - width - 3), 0),
  })
  pcall(vim.api.nvim_win_call, win, function() vim.cmd("popup " .. MENU) end)
  pcall(vim.api.nvim_win_close, win, true)
end

return M
