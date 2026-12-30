--- What two core keys do, loaded when one is pressed (keymaps.lua maps them).

local M = {}

--- <leader>s: toggle camelCase / snake_case for the word under the cursor.
function M.switch_case()
  local line, col = unpack(vim.api.nvim_win_get_cursor(0))
  local word       = vim.fn.expand("<cword>")
  local word_start = vim.fn.matchstrpos(vim.fn.getline("."), "\\k*\\%" .. (col + 1) .. "c\\k*")[2]

  if word:find("[a-z][A-Z]") then
    local snake = word:gsub("([a-z])([A-Z])", "%1_%2"):lower()
    vim.api.nvim_buf_set_text(0, line - 1, word_start, line - 1, word_start + #word, { snake })
  elseif word:find("_[a-z]") then
    local camel = word:gsub("(_)([a-z])", function(_, l) return l:upper() end)
    vim.api.nvim_buf_set_text(0, line - 1, word_start, line - 1, word_start + #word, { camel })
  else
    vim.notify("Not camelCase or snake_case", vim.log.levels.WARN)
  end
end

--- <C-w>u: list the unsaved buffers in the quickfix window.
function M.modified_buffers()
  local items = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf)
      and vim.api.nvim_get_option_value("modified", { buf = buf })
    then
      local name = vim.api.nvim_buf_get_name(buf)
      table.insert(items, {
        bufnr    = buf,
        filename = name ~= "" and name or "[No Name]",
        lnum     = 1,
        col      = 0,
        text     = name ~= "" and name or "[No Name]",
      })
    end
  end
  if #items > 0 then
    vim.fn.setqflist({}, " ", { title = "Modified Buffers", items = items })
    vim.cmd("copen")
  else
    vim.notify("No modified buffers.", vim.log.levels.INFO)
  end
end

return M
