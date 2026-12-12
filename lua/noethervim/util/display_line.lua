--- Blank lines at a screen line: `g[<Space>` / `g]<Space>`.
---
--- Neovim's `[<Space>` / `]<Space>` add blank lines above or below the
--- cursor's line. In wrapped prose a line is often a whole paragraph shown
--- as several screen lines, and these are their screen-line counterparts,
--- as `gj` is `j`'s: the paragraph is split where the cursor's screen line
--- starts (`g[`) or ends (`g]`), and the blank lines go in between. On the
--- first or last screen line, or a line that does not wrap, they do
--- exactly what `[<Space>` / `]<Space>` do.
---
--- Where a screen line ends is Neovim's to say. 'wrap', 'linebreak',
--- 'breakindent', 'showbreak' and inline virtual text (inlay hints) all
--- move it, so nothing here measures text widths. nvim_win_text_height()
--- reports the virtual column at which each screen line of a buffer line is
--- full, from the layout code the window is drawn with, and virtcol2col()
--- names the character that starts the next one.
---
--- Registered in keymaps.lua as an `operatorfunc`, as Neovim registers its
--- own pair, so a count adds that many blank lines and `.` repeats.
local M = {}

--- Byte offsets (0-based) at which the screen lines of `lnum` start in
--- `win`; the first is always 0.
---@param win integer
---@param lnum integer 1-based
---@return integer[]
function M.starts(win, lnum)
  local starts = { 0 }
  local row = lnum - 1
  local len = #vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), row, lnum, true)[1]
  -- A start_vcol leaves out the virtual lines above, and `fill` counts the
  -- ones below: neither holds text.
  local height = vim.api.nvim_win_text_height(win, { start_row = row, end_row = row, start_vcol = 0 })
  for k = 1, height.all - height.fill - 1 do
    local full = vim.api.nvim_win_text_height(win,
      { start_row = row, end_row = row, start_vcol = 0, max_height = k })
    local byte = vim.fn.virtcol2col(win, lnum, full.end_vcol + 1) - 1
    if byte <= starts[#starts] or byte >= len then break end
    starts[#starts + 1] = byte
  end
  return starts
end

local function blank(c)
  return c == " " or c == "\t"
end

--- Where to split `line` for a screen line starting at byte `at`, or nil
--- to split nowhere. A break inside a word (no 'linebreak', or after the
--- `-` of `well-known`) moves back to the word's start, so the word goes
--- whole to the second half, unless the word is all that the screen line
--- before it holds: then there is no better place than where it wraps.
---@param line string
---@param at integer byte offset where the screen line starts
---@param floor integer byte offset where the screen line before it starts
---@return integer?
local function split_point(line, at, floor)
  if not blank(line:sub(at, at)) and not blank(line:sub(at + 1, at + 1)) then
    local word = at
    while word > floor and not blank(line:sub(word, word)) do word = word - 1 end
    if line:sub(floor + 1, word):find("%S") then at = word end
  end
  return at
end

---@param above boolean
local function add(above)
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local lnum, col = unpack(vim.api.nvim_win_get_cursor(win))
  local blanks = vim.fn["repeat"]({ "" }, vim.v.count1)

  local line = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, true)[1]
  local starts = M.starts(win, lnum)
  local r = 1
  while starts[r + 1] and starts[r + 1] <= col do r = r + 1 end

  -- The start of the cursor's screen line (above) or of the one below it.
  local at, floor
  if above and r > 1 then
    at, floor = starts[r], starts[r - 1]
  elseif not above and starts[r + 1] then
    at, floor = starts[r + 1], starts[r]
  end
  at = at and split_point(line, at, floor)

  local left = at and line:sub(1, at):gsub("%s+$", "")
  local rest = at and line:sub(at + 1)
  local right = rest and rest:gsub("^%s+", "")
  if not at or left == "" or right == "" then
    -- Nothing to split: Neovim's own `[<Space>` / `]<Space>`.
    local at_line = above and lnum - 1 or lnum
    vim.api.nvim_buf_set_lines(buf, at_line, at_line, true, blanks)
    return
  end

  -- The second half starts a line of its own, indented as Enter would
  -- indent it with 'autoindent'.
  local indent = vim.bo[buf].autoindent and line:match("^%s*") or ""
  local lines = { left }
  vim.list_extend(lines, blanks)
  lines[#lines + 1] = indent .. right
  vim.api.nvim_buf_set_lines(buf, lnum - 1, lnum, true, lines)

  -- The cursor stays on its character, wherever that went.
  local right_start = at + (#rest - #right)
  if col < at then
    vim.api.nvim_win_set_cursor(win, { lnum, math.max(0, math.min(col, #left - 1)) })
  else
    vim.api.nvim_win_set_cursor(win, { lnum + #blanks + 1, #indent + math.max(0, col - right_start) })
  end
end

--- `operatorfunc` entry points; see keymaps.lua.
function M.above() add(true) end
function M.below() add(false) end

return M
