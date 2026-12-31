--- A small float that says something and offers keys for it: a few lines
--- ending in a `[K]ey action` line, a key per action, and `c`, `q` or
--- `<Esc>` to dismiss. The last line is the legend, since the window has no
--- other place to say what it takes.

local M = {}

---@class noethervim.PopupOpts
---@field at? "mouse"|"cursor"  where it opens (default: the mouse)

---@param lines string[]
---@param actions table<string, fun()>  key -> action; the float closes first
---@param opts? noethervim.PopupOpts
function M.open(lines, actions, opts)
  local width = 0
  for _, l in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(l)) end
  width = math.min(width, vim.o.columns - 2)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  local place
  if opts and opts.at == "cursor" then
    place = { relative = "cursor", row = 1, col = 0 }
  else
    -- Above the click, for a statusline at the bottom; below it when there
    -- is no room above, for a bar at the top.
    local mouse = vim.fn.getmousepos()
    local above = mouse.screenrow - #lines - 3
    place = { relative = "editor", row = above >= 0 and above or mouse.screenrow, col = mouse.screencol }
  end
  local win = vim.api.nvim_open_win(buf, true, vim.tbl_extend("error", place, {
    width  = width,
    height = #lines,
    style  = "minimal",
    border = "rounded",
  }))

  local function close() pcall(vim.api.nvim_win_close, win, true) end
  local km = { buf = buf, silent = true, nowait = true }
  for key, action in pairs(actions) do
    vim.keymap.set("n", key, function() close(); action() end, km)
  end
  for _, key in ipairs({ "c", "q", "<Esc>" }) do
    if not actions[key] then vim.keymap.set("n", key, close, km) end
  end
end

return M
