-- NoetherVim's user commands. Sourced at VeryLazy, after your files, so each
-- goes through noethervim.default: a command of yours by the same name stays.
local command = require("noethervim.default").command

-- ──────────────────────────────────────────────────────────────
--  Reset  -- close all buffers and show a clean dashboard
-- ──────────────────────────────────────────────────────────────

command("Reset", function(opts)
  local bufs = vim.api.nvim_list_bufs()
  if not opts.bang then
    for _, buf in ipairs(bufs) do
      if vim.api.nvim_get_option_value("modified", { buf = buf }) then
        vim.notify("Unsaved changes. Use :Reset! to force.", vim.log.levels.ERROR)
        return
      end
    end
  end
  for _, buf in ipairs(bufs) do
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = opts.bang })
    end
  end
  pcall(function() require("snacks").dashboard() end)
end, {
  bang = true,
  desc = "close all buffers and open dashboard",
})

-- ──────────────────────────────────────────────────────────────
--  DiffOrig  -- diff the current buffer against its on-disk version
-- ──────────────────────────────────────────────────────────────

command("DiffOrig", function()
  local ft        = vim.bo.filetype
  local orig_tail = vim.fn.expand("%:t")
  if orig_tail == "" then orig_tail = "[No Name]" end
  vim.cmd("vert new")
  vim.bo.buftype   = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.bo.filetype  = ft
  vim.cmd("r ++edit #")
  vim.cmd("0d_")
  -- Tag the scratch buffer so the statusline / tabline / winbar can tell
  -- which window is the on-disk side. pcall guards against E95 when the
  -- name is already taken (e.g. a leftover scratch from a prior DiffOrig).
  pcall(vim.api.nvim_buf_set_name, 0, ("[disk] %s"):format(orig_tail))
  -- Mark this as a DiffOrig scratch so SpecialStatusline doesn't catch it
  -- on its buftype=nofile rule and render the minimal help-style bar
  -- (e.g. if the user :bdelete's the original window with autowrite on).
  vim.b.noethervim_diff_scratch = true
  vim.cmd("diffthis")
  vim.cmd("wincmd p")
  vim.cmd("diffthis")
end, { desc = "diff buffer against on-disk file" })

-- ──────────────────────────────────────────────────────────────
--  Redir  -- redirect :command / !shell output to scratch buffer
-- ──────────────────────────────────────────────────────────────

command("Redir", function(opts)
  local cmd = opts.args
  local output
  if cmd:sub(1, 1) == "!" then
    output = vim.fn.system(cmd:sub(2))
  else
    output = vim.api.nvim_exec2(cmd, { output = true }).output
  end
  vim.cmd("tabnew")
  vim.bo.buflisted = false
  vim.bo.buftype = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.bo.swapfile = false
  local lines = vim.split(output or "", "\n")
  table.insert(lines, 1, cmd)
  table.insert(lines, 2, "----")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
end, { nargs = 1, desc = "redirect command output to scratch buffer" })

-- ──────────────────────────────────────────────────────────────
--  Web search command (:Search [<engine>|set] <query>)
-- ──────────────────────────────────────────────────────────────

require("noethervim.util.web_search")

-- string:replace was removed -- use require("noethervim.util").str_replace() instead.
