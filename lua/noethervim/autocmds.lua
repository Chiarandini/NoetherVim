-- NoetherVim core autocommands

-- ──────────────────────────────────────────────────────────────
--  q-to-quit for non-editing windows
--  Philosophy: any window you can't usefully edit should close
--  with a single `q` keypress (no macro-recording concern there).
-- ──────────────────────────────────────────────────────────────
-- The list lives in noethervim.profiles.classes, with `q_close` from
-- lua/config.lua already applied to it.

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("noethervim_q_close", { clear = true }),
  pattern = require("noethervim.profiles.classes").q_close,
  callback = function(ev)
    vim.keymap.set("n", "q", "<cmd>close<cr>", { buf = ev.buf, silent = true, nowait = true })
  end,
})

-- ──────────────────────────────────────────────────────────────
--  NoetherVim's own files open read-only
--  However one is opened (gf or <C-]> on an import string, gd into a
--  module, :e): lazy.nvim manages the installed copy, and an edit there is
--  overwritten by the next :Lazy update or stops it. A checkout loaded with
--  vim.g.noethervim_dev stays editable.
-- ──────────────────────────────────────────────────────────────

if not require("noethervim.util").editable() then
  local init = vim.api.nvim_get_runtime_file("lua/noethervim/init.lua", false)[1]
  local root = init and vim.uv.fs_realpath(vim.fn.fnamemodify(init, ":h:h:h"))
  if root then
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = vim.api.nvim_create_augroup("noethervim_readonly_source", { clear = true }),
      callback = function(ev)
        local file = vim.uv.fs_realpath(ev.match)
        if file and vim.startswith(file, root .. "/") then
          vim.bo[ev.buf].readonly = true
          vim.bo[ev.buf].modifiable = false
          -- What can be done about the file is in the winbar, and on <CR>.
          local locked = require("noethervim.inspect.locked")
          if locked.mark(ev.buf, file) then
            vim.keymap.set("n", "<CR>", function() locked.menu({ at = "cursor" }) end,
              { buf = ev.buf, desc = "what to do with this file" })
          end
        end
      end,
    })
  end
end

-- ──────────────────────────────────────────────────────────────
--  Mouse movement does not answer a y/n question
--  With 'mousemoveevent' on, Neovim takes each movement as a wrong answer
--  and asks again, as in "The file has been changed since reading it".
-- ──────────────────────────────────────────────────────────────

local mouse_move = vim.keycode("<MouseMove>")
vim.on_key(function(key, typed)
  if ((typed or "") .. key):find(mouse_move, 1, true) and vim.api.nvim_get_mode().mode == "r?" then return "" end
end, vim.api.nvim_create_namespace("noethervim_prompt_mouse"))

-- ──────────────────────────────────────────────────────────────
--  Auto-disable diff mode when a diff buffer is no longer visible.
--  Closing one half of a `:diffthis` pair (or `:Gdiff`, gitsigns'
--  diffthis, `:DiffOrig`, etc.) leaves the surviving window with
--  &diff still set, which silently changes wrap/foldmethod/cursor-bind
--  for the rest of the session. We listen on BufHidden / BufWipeout
--  (NOT BufWinLeave) so simply switching tabs or windows while the
--  diff buffer is still on screen doesn't tear the diff down.
--  BufHidden fires only when the buffer has no remaining windows
--  showing it, which is exactly when the leftover &diff is unwanted.
-- ──────────────────────────────────────────────────────────────

-- Track which buffers are participating in a diff so we can detect when
-- a hidden one was the trigger. `diff` is a window-local option (per
-- `:h 'diff'`), so we can't read it off the buffer at BufHidden time -
-- the window has already gone. We mark `b:noethervim_was_diff = true`
-- whenever any window shows that buffer in diff mode (OptionSet on
-- `diff` fires for the affected window) and consume the flag below.
vim.api.nvim_create_autocmd("OptionSet", {
  group   = vim.api.nvim_create_augroup("noethervim_diff_track", { clear = true }),
  pattern = "diff",
  callback = function()
    if vim.v.option_new == "1" or vim.v.option_new == true then
      vim.b.noethervim_was_diff = true
    end
  end,
})

vim.api.nvim_create_autocmd({ "BufHidden", "BufWipeout" }, {
  group = vim.api.nvim_create_augroup("noethervim_diff_cleanup", { clear = true }),
  callback = function(ev)
    -- Only act for buffers we've seen participating in a diff. Cheaper
    -- and avoids running diffoff on every random hide event.
    if not vim.b[ev.buf].noethervim_was_diff then return end
    vim.b[ev.buf].noethervim_was_diff = nil
    vim.schedule(function()
      for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
          if vim.api.nvim_win_is_valid(win) and vim.wo[win].diff then
            pcall(function()
              vim.api.nvim_win_call(win, function() vim.cmd("diffoff") end)
            end)
          end
        end
      end
    end)
  end,
})

-- ──────────────────────────────────────────────────────────────
--  Auto-reload buffers when focus returns or the cursor rests
-- ──────────────────────────────────────────────────────────────
-- Neovim notices a file changed on disk only when something runs
-- `:checktime`. Until then a clean buffer goes on showing the old contents,
-- and an edit made in that window turns what would have been a silent
-- 'autoread' reload into a conflict. Normal-mode edits (`x`, `dd`, `p`) fire
-- none of the focus or insert events, so CursorHold is in the set too: a
-- buffer left alone for 'updatetime' picks up a change another program made
-- (a formatter, git, an agent in another pane) before you start editing it.
--
-- The trigger set fires rapidly during workflows that thrash focus or
-- buffer enters -- e.g. a VimTeX continuous compile that bounces between
-- the tex source, log/aux scratch buffers, and the PDF viewer. Each
-- bare `:checktime` walks every loaded buffer, and the resulting UI churn
-- (tab modified flags, statusline redraws) shows up as flicker. Coalesce
-- bursts into a single trailing-edge call so checktime runs at most once
-- per ~100ms. Legitimate reloads still feel instant; the cost is a tiny
-- delay before an externally-edited file pops back in.

do
  local pending = false
  vim.api.nvim_create_autocmd(
    -- Not FileChangedShell: `:checktime` fires it each time for a deleted
    -- file, so one check would set off the next for as long as it is open.
    { "FocusGained", "BufEnter", "InsertEnter", "InsertLeave", "CursorHold" },
    {
      group   = vim.api.nvim_create_augroup("noethervim_autoread", { clear = true }),
      pattern = "*",
      callback = function()
        if pending then return end
        pending = true
        vim.defer_fn(function()
          pending = false
          pcall(vim.api.nvim_command, "checktime")
        end, 100)
      end,
    }
  )
end

-- ──────────────────────────────────────────────────────────────
--  Out-of-sync detection
--  When a file changes on disk and the buffer is not reloaded from it,
--  the two have diverged. Neovim records the file's new timestamp as it
--  reports the change, so it reports each change once and then says
--  nothing more. Latch it onto the buffer for the statusline, which
--  shows it whether or not the buffer has edits of its own.
--  Cleared on the next write or read.
-- ──────────────────────────────────────────────────────────────

-- Deleting the file behind a buffer leaves the buffer intact, still holding
-- the path and the only remaining copy of the contents, with nothing on
-- screen to say so. `checktime` above reports it as `v:fcs_reason ==
-- "deleted"`, so the detection is already paid for; latch it onto the buffer
-- for the statusline to read. Cleared by the next write, which recreates
-- the file, or by a re-read.
--
-- Defining this autocmd also switches off Neovim's own warning for every
-- reason, so a reason it does not handle goes unreported entirely. "mode"
-- and "time" leave the contents alone and need nothing.

vim.api.nvim_create_autocmd("FileChangedShell", {
  group = vim.api.nvim_create_augroup("noethervim_out_of_sync_set", { clear = true }),
  callback = function(ev)
    local reason = vim.v.fcs_reason
    if reason == "deleted" then
      vim.b[ev.buf].noethervim_file_missing = true
      vim.b[ev.buf].noethervim_out_of_sync = nil
      vim.cmd.redrawstatus()
    -- "conflict": the buffer has edits, so 'autoread' could not reload it.
    -- "changed": the buffer has none, but 'autoread' is off. Undoing the
    -- edits of a "conflict" lands in the same state by another road.
    elseif reason == "conflict" or reason == "changed" then
      vim.b[ev.buf].noethervim_out_of_sync = true
      vim.b[ev.buf].noethervim_file_missing = nil -- it may have come back
      vim.cmd.redrawstatus()
    end
  end,
})

-- The other direction: a buffer with a name and nothing at that path yet,
-- from `:e newfile.txt`. Neovim says `[New]` once, on the cmdline, and then
-- the buffer is indistinguishable from one backed by a file. Latch it so the
-- statusline can keep saying so for as long as it is true. BufNewFile fires
-- exactly when a file is opened for editing and does not exist.
vim.api.nvim_create_autocmd("BufNewFile", {
  group = vim.api.nvim_create_augroup("noethervim_new_file_set", { clear = true }),
  callback = function(ev)
    vim.b[ev.buf].noethervim_new_file = true
  end,
})

vim.api.nvim_create_autocmd({ "BufWritePost", "BufReadPost" }, {
  group = vim.api.nvim_create_augroup("noethervim_out_of_sync_clear", { clear = true }),
  callback = function(ev)
    vim.b[ev.buf].noethervim_out_of_sync = nil
    vim.b[ev.buf].noethervim_file_missing = nil
    -- A write creates the file, so the buffer is backed from here on.
    vim.b[ev.buf].noethervim_new_file = nil
    vim.cmd.redrawstatus()
  end,
})

-- ──────────────────────────────────────────────────────────────
--  Terminal window tweaks
-- ──────────────────────────────────────────────────────────────

local term_group = vim.api.nvim_create_augroup("noethervim_term", { clear = true })

vim.api.nvim_create_autocmd("TermOpen", {
  group = term_group,
  callback = function(ev)
    -- Terminals can be created in a buffer that is not on screen yet
    -- (betterTerm, Snacks.terminal), so set them on the windows actually showing
    -- this buffer instead of whichever window happens to be current.
    for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
      vim.wo[win].number         = false
      vim.wo[win].relativenumber = false
      vim.wo[win].scrolloff      = 0
    end
    -- Once the event is over: a plugin may fill a terminal nobody sees
    -- (neotest's output), and its buffer is current only while it does.
    -- Starting Insert there would leave it on in the file being edited.
    vim.schedule(function()
      if vim.api.nvim_get_current_buf() == ev.buf and vim.fn.mode() == "n" then vim.cmd.startinsert() end
    end)
  end,
})

-- 'timeoutlen' is global and defaults to a full second, so the <Esc><Esc>
-- exit mapping would hold a single <Esc> back that long before passing it
-- to whatever is running in the terminal. Shorten it for the duration of
-- terminal mode; <Esc><Esc> is the only multi-key mapping there.
local saved_timeoutlen

vim.api.nvim_create_autocmd("TermEnter", {
  group = term_group,
  callback = function()
    saved_timeoutlen = saved_timeoutlen or vim.o.timeoutlen
    vim.o.timeoutlen = 300
  end,
})

vim.api.nvim_create_autocmd("TermLeave", {
  group = term_group,
  callback = function()
    if saved_timeoutlen then
      vim.o.timeoutlen = saved_timeoutlen
      saved_timeoutlen = nil
    end
  end,
})

-- ──────────────────────────────────────────────────────────────
--  Statusline redraw on window close
-- ──────────────────────────────────────────────────────────────
-- The filetype profiles live in profiles/apply.lua.

-- Whether a window is the current one decides which statusline it gets, and
-- closing a float changes the answer for the window underneath without
-- necessarily marking its statusline dirty. The result is a window that
-- still wears the dimmed inactive bar until something unrelated forces a
-- redraw. Cheap to rule out: WinClosed fires rarely.
vim.api.nvim_create_autocmd("WinClosed", {
  group    = vim.api.nvim_create_augroup("noethervim_statusline_redraw", { clear = true }),
  callback = function() vim.schedule(function() pcall(vim.api.nvim_command, "redrawstatus!") end) end,
})

-- ──────────────────────────────────────────────────────────────
--  Restore last cursor position
-- ──────────────────────────────────────────────────────────────
-- In-house replacement for ethanholz/nvim-lastplace: that plugin's
-- BufRead handler registered a fresh buffer-local BufWinEnter autocmd
-- on every read with no dedup, so handlers piled up over a session
-- (and exploded quadratically whenever the quickfix buffer churned).
-- All we actually need is the classic '"-mark jump, scheduled so it
-- runs after filetype detection has settled.

local lastplace_ignore_buftype  = { quickfix = true, nofile = true, help = true }
local lastplace_ignore_filetype = { gitcommit = true, gitrebase = true, svn = true, hgcommit = true }

vim.api.nvim_create_autocmd("BufReadPost", {
  group = vim.api.nvim_create_augroup("noethervim_lastplace", { clear = true }),
  callback = function(ev)
    local buf = ev.buf
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf)
          or lastplace_ignore_buftype[vim.bo[buf].buftype]
          or lastplace_ignore_filetype[vim.bo[buf].filetype] then
        return
      end
      local mark = vim.api.nvim_buf_get_mark(buf, '"')
      if mark[1] <= 0 or mark[1] > vim.api.nvim_buf_line_count(buf) then return end
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        -- Respect an explicit position (`nvim +42 file`, a quickfix
        -- jump, ...): only restore when the cursor still sits on line 1.
        if vim.api.nvim_win_get_cursor(win)[1] == 1 then
          pcall(vim.api.nvim_win_set_cursor, win, mark)
          -- open folds at the restored position and center the view
          vim.api.nvim_win_call(win, function() vim.cmd("normal! zvzz") end)
        end
      end
    end)
  end,
})

-- ──────────────────────────────────────────────────────────────
--  Folds
-- ──────────────────────────────────────────────────────────────
-- options.lua folds by the tree-sitter tree. A language server that can
-- fold knows the structure better (texlab's environments and sections),
-- so while one is attached to a buffer its folds are used, and the tree's
-- again when the last one detaches. Only NoetherVim's own two expressions
-- are swapped for each other: a 'foldexpr' of yours, or of another plugin,
-- is never touched. Nothing is written when the window already has the
-- right one, because setting 'foldexpr' makes the LSP client drop the
-- buffer's folding ranges and ask the server again.

local TREE_FOLDS   = "v:lua.vim.treesitter.foldexpr()"
local SERVER_FOLDS = "v:lua.vim.lsp.foldexpr()"

vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach", "BufWinEnter" }, {
  group = vim.api.nvim_create_augroup("noethervim_folds", { clear = true }),
  callback = function(ev)
    local leaving = ev.event == "LspDetach" and ev.data.client_id or nil
    local want = TREE_FOLDS
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = ev.buf, method = "textDocument/foldingRange" })) do
      if client.id ~= leaving then want = SERVER_FOLDS end
    end
    for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
      local has = vim.wo[win].foldexpr
      if has ~= want and (has == TREE_FOLDS or has == SERVER_FOLDS) then
        require("noethervim.default").setlocal(ev.buf, "foldexpr", want, { win = win })
      end
    end
  end,
})

-- A closed fold's line ends with the number of lines the fold hides. It is
-- drawn as the screen is, so nothing has to follow folds opening and
-- closing. Only under NoetherVim's empty 'foldtext': a 'foldtext' of yours
-- draws the whole line itself. Neovim draws no `eol` virtual text on a
-- closed fold's line, so the count is an overlay where the line's text
-- ends, or as far right as it still fits. `combine` keeps the cells'
-- Folded background under it, where an overlay's own highlight would
-- replace it.
local fold_count = vim.api.nvim_create_namespace("noethervim.fold_count")
local fold_arrow = require("noethervim.util.icons").downleftarrow

vim.api.nvim_set_decoration_provider(fold_count, {
  on_win = function(_, win, buf, toprow, botrow)
    if not vim.wo[win].foldenable or vim.wo[win].foldtext ~= "" then return false end
    vim.api.nvim_win_call(win, function()
      local info = vim.fn.getwininfo(win)[1]
      local room = info.width - info.textoff
      local leftcol = vim.fn.winsaveview().leftcol
      local lnum = toprow + 1
      while lnum <= botrow + 1 do
        local last = vim.fn.foldclosedend(lnum)
        if last == -1 then
          lnum = lnum + 1
        else
          local text = (" %s %d "):format(fold_arrow, last - lnum)
          local col = vim.fn.strdisplaywidth(vim.fn.getline(lnum)) - leftcol
          vim.api.nvim_buf_set_extmark(buf, fold_count, lnum - 1, 0, {
            virt_text = { { text, "MoreMsg" } },
            virt_text_pos = "overlay",
            hl_mode = "combine",
            virt_text_win_col = math.max(0, math.min(col, room - vim.fn.strdisplaywidth(text))),
            ephemeral = true,
          })
          lnum = last + 1
        end
      end
    end)
    return false
  end,
})
