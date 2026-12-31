-- Winbar components. The bar is for a window you may not know what to do
-- with: it says what this is and offers the next step, and is gone the rest of
-- the time. Each can also be done from the keyboard.

local ctx = require("noethervim.lib.statusline.context")
local conditions = require("heirline.conditions")
local utils = require("heirline.utils")

local M = {}

-- Label each side of a diff so it's obvious which window is which.
-- Active only when the window's `diff` flag is set, so the winbar row
-- collapses away in non-diff windows. The buftype/modified heuristics
-- cover the three common shapes:
--   * :DiffOrig scratch side  -> buftype=nofile         -> ON DISK
--   * :DiffOrig original side -> modified=true          -> MODIFIED
--   * two-file :diffthis      -> neither                -> DIFF
M.DiffLabel = {
  condition = function() return vim.wo.diff end,
  init = function(self)
    local name = vim.api.nvim_buf_get_name(0)
    local tail = vim.fn.fnamemodify(name, ":t")
    if tail == "" then tail = "[No Name]" end
    self.filename = tail

    if vim.bo.buftype == "nofile" then
      self.tag    = "ON DISK"
      self.tag_hl = { fg = ctx.colors.green, bold = true }
    elseif vim.bo.modified then
      self.tag    = "MODIFIED (in memory)"
      self.tag_hl = { fg = ctx.colors.light_orange, bold = true }
    else
      self.tag    = "DIFF"
      self.tag_hl = { fg = ctx.colors.text_gray, bold = true }
    end
  end,
  {
    provider = function(self) return "  " .. self.tag .. "   " end,
    hl       = function(self) return self.tag_hl end,
  },
  {
    provider = function(self) return self.filename .. "  " end,
    hl       = function() return { fg = ctx.colors.text_gray } end,
  },
}

---@class noethervim.WinbarNotice
---@field what    string
---@field state?  string
---@field hl      string   a palette colour, for `state`, or for `what` without one
---@field buttons { [1]: string, [2]: fun() }[]  at most two
---@field hint?   string

--- What the winbar has to say about the current buffer, if anything.
---@return noethervim.WinbarNotice?
local function notice()
  local b = vim.b
  if b.noethervim_file_missing then
    return { what = "Deleted from disk; this buffer has the only copy", hl = "red",
      buttons = { { "Write it back", function() vim.cmd("write") end } }, hint = ":w" }
  end
  if b.noethervim_out_of_sync then
    local compare = { "Compare", function() vim.cmd("DiffOrig") end }
    if vim.bo.modified then
      return { what = "Changed on disk since you started editing", hl = "red",
        buttons = { compare }, hint = ":DiffOrig" }
    end
    return { what = "Changed on disk; this is the old version", hl = "yellow",
      buttons = { { "Reload", function() vim.cmd("edit") end }, compare }, hint = ":e  :DiffOrig" }
  end
  if not b.noethervim_source then return nil end
  local source = require("noethervim.inspect.locked").source()
  if not source then return nil end
  local buttons = {}
  for i, action in ipairs(source.actions) do buttons[i] = { action.label, action.run } end
  return { what = source.what, state = source.state, hl = source.on and "green" or source.state and "yellow" or "text_gray",
    buttons = buttons, hint = "<CR> for a menu" }
end

--- A button. A click leaves the cursor where it was, which may be another
--- window, so the clicked one is entered first.
---@param name string
---@param label fun(self: table): string?
---@param run fun()
local function button(name, label, run)
  return {
    condition = function(self) return label(self) ~= nil end,
    { provider = " " },
    {
      on_click = {
        name = "heirline_winbar_" .. name,
        callback = function()
          local win = vim.fn.getmousepos().winid
          if win ~= 0 then vim.api.nvim_set_current_win(win) end
          run()
        end,
      },
      provider = function(self) return " " .. label(self) .. " " end,
      hl = function() return { fg = ctx.colors.text_gray, bg = ctx.colors.light_gray, bold = true } end,
    },
  }
end

local function notice_button(i)
  -- Asked again on the click: heirline keeps one callback per name, for
  -- every window that shows the bar.
  return button("notice" .. i, function(self) return self.notice.buttons[i] and self.notice.buttons[i][1] end, function()
    local now = notice()
    if now and now.buttons[i] then now.buttons[i][2]() end
  end)
end

M.Notice = {
  condition = function(self)
    self.notice = notice()
    return self.notice ~= nil
  end,
  {
    provider = function(self) return " " .. self.notice.what .. (self.notice.state and ": " or " ") end,
    hl = function(self) return { fg = self.notice.state and ctx.colors.text_gray or ctx.colors[self.notice.hl] } end,
  },
  {
    condition = function(self) return self.notice.state ~= nil end,
    provider = function(self) return self.notice.state .. " " end,
    hl = function(self) return { fg = ctx.colors[self.notice.hl], bold = true } end,
  },
  notice_button(1),
  notice_button(2),
  {
    -- `%<`: a narrow window drops the hint first.
    provider = function(self) return "%<" .. (self.notice.hint and "  " .. self.notice.hint or "") end,
    hl = function() return { fg = ctx.colors.text_unselected } end,
  },
}

--- The window holding :DiffOrig's disk side in this tab, if there is one.
local function disk_side()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.b[vim.api.nvim_win_get_buf(win)].noethervim_diff_scratch then return win end
  end
end

-- The way out of :DiffOrig, which clicking the pencil opens: closing its disk
-- side ends the diff (the cleanup in autocmds.lua).
vim.list_extend(M.DiffLabel, {
  button("diff_close", function() return disk_side() and "Close diff" or nil end, function()
    local win = disk_side()
    if win then vim.api.nvim_win_close(win, true) end
  end),
  {
    condition = function() return vim.bo.buftype == "" and disk_side() ~= nil end,
    provider = "%<  ]c next change  do take the disk version",
    hl = function() return { fg = ctx.colors.text_unselected } end,
  },
})

return M
