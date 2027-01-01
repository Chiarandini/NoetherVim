--- A centred float that explains something and offers a key or two, and a
--- record of the notices that have been shown, for the ones that show once.
---
--- Two notices use it: a bundle recommending itself for a filetype
--- (noethervim.catalog.recommend) and the first plugin snippet file opened
--- read-only (noethervim.snippets.host). A float rather than a toast,
--- because both ask for a decision and name the keys that make it, and a
--- toast that times out takes the keys with it.
---
--- "Shown" is recorded in stdpath("state")/noethervim/notices, outside your
--- config, as one key per line. Deleting the file shows them all again.

local M = {}

local state_file = vim.fn.stdpath("state") .. "/noethervim/notices"

---@return table<string, true>
local function shown()
  local out = {}
  if vim.fn.filereadable(state_file) == 1 then
    for _, key in ipairs(vim.fn.readfile(state_file)) do out[key] = true end
  end
  return out
end

--- Whether the notice `key` has been shown before, in any session.
---@param key string
---@return boolean
function M.seen(key)
  return shown()[key] == true
end

---@param key string
---@param value true?
local function record(key, value)
  local keys = shown()
  keys[key] = value
  local list = vim.tbl_keys(keys)
  table.sort(list)
  require("noethervim.util").write_state(state_file, list)
end

--- Record that the notice `key` has been shown.
---@param key string
function M.mark(key) record(key, true) end

--- Let the notice `key` show again.
---@param key string
function M.forget(key) record(key, nil) end

--- Say something once, ever, and leave it on the screen until <Esc>: a message
--- that teaches a key is no use to someone who is still finding the window it
--- is in.
---@param key string
---@param text string
---@param title? string
---@param keys? { [1]: string, [2]: string }[]  keys and what they do, a line each
function M.teach(key, text, title, keys)
  if M.seen(key) then return end
  M.mark(key)
  local wide, lines = 0, M.wrap(text, 50)
  if keys then lines[#lines + 1] = "" end
  keys = vim.tbl_map(function(k) return { require("noethervim.util").shown(k[1]), k[2] } end, keys or {})
  for _, k in ipairs(keys) do wide = math.max(wide, #k[1]) end
  for _, k in ipairs(keys) do lines[#lines + 1] = ("`%s`%s  %s"):format(k[1], (" "):rep(wide - #k[1]), k[2]) end
  vim.notify(table.concat(lines, "\n") .. "\n\nThis shows once. `<Esc>` in Normal mode closes it.", vim.log.levels.INFO,
    { title = title or "NoetherVim", timeout = 0 })
end

--- Wrap `text` to `width` columns.
---@param text string
---@param width integer
---@return string[]
function M.wrap(text, width)
  local lines, line = {}, ""
  for word in text:gmatch("%S+") do
    if #line + #word + 1 > width and line ~= "" then
      table.insert(lines, line)
      line = word
    else
      line = line == "" and word or (line .. " " .. word)
    end
  end
  if line ~= "" then table.insert(lines, line) end
  return lines
end

---@class noethervim.NoticeKey
---@field [1] string lhs
---@field [2] fun() run after the float closes
---@field desc string

---@class noethervim.Notice
---@field lines string[] the text, already wrapped
---@field keys? noethervim.NoticeKey[] keys besides <Esc> and q, which close it
---@field width? integer columns of text; the longest line by default

--- Show `spec` in a centred float that takes the cursor. <Esc> and q close
--- it; each of `spec.keys` closes it and then runs.
---@param spec noethervim.Notice
---@return integer? win nil when the screen was too small and it became a message
function M.float(spec)
  local width = spec.width or 0
  if width == 0 then
    for _, line in ipairs(spec.lines) do
      width = math.max(width, vim.fn.strdisplaywidth(line))
    end
  end
  width = math.min(width, vim.o.columns - 6)
  -- Too small a screen for a float worth reading: say it as a message,
  -- without the keys, which the text names anyway.
  if width < 24 or vim.o.lines < 8 then
    vim.notify(table.concat(spec.lines, "\n"), vim.log.levels.INFO, { title = "NoetherVim" })
    return nil
  end
  -- Rows as wrapped, so the last line (the keys) is never cut off.
  local height = 0
  for _, line in ipairs(spec.lines) do
    height = height + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / width))
  end
  height = math.min(height, vim.o.lines - 4)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, spec.lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", style = "minimal", border = "rounded",
    title = " NoetherVim ", title_pos = "center",
    width = width + 2, height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width - 2) / 2),
  })
  vim.wo[win].wrap = true

  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  for _, key in ipairs(spec.keys or {}) do
    vim.keymap.set("n", key[1], function()
      close()
      key[2]()
    end, { buf = buf, nowait = true, desc = key.desc })
  end
  for _, lhs in ipairs({ "<Esc>", "q" }) do
    vim.keymap.set("n", lhs, close, { buf = buf, nowait = true, desc = "close" })
  end
  return win
end

return M
