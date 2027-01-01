--- :NoetherVim language: for the language of this file, what is there, what
--- is missing and the next step, and where to learn it.

local M = {}

local ICON = { ok = { "✓", "DiagnosticOk" }, missing = { "✗", "DiagnosticError" },
  waiting = { "…", "DiagnosticWarn" }, note = { "·", "Comment" } }
local ns = vim.api.nvim_create_namespace("noethervim.language")

--- A terminal below with `cmd` typed and not run: you read it, and <CR> is
--- yours to press.
local shell ---@type { buf: integer, job: integer, cwd: string? }?

---@param cmd string
---@param cwd? string
function M.type_command(cmd, cwd)
  -- The terminal of the command before, if that has ended.
  if shell and vim.api.nvim_buf_is_valid(shell.buf) and shell.cwd == cwd
    and #(vim.api.nvim_get_proc_children(vim.fn.jobpid(shell.job)) or {}) == 0 then
    local win = vim.fn.bufwinid(shell.buf)
    if win ~= -1 then vim.api.nvim_set_current_win(win) else vim.cmd("botright 12split | buffer " .. shell.buf) end
    vim.cmd.startinsert()
    return vim.fn.chansend(shell.job, cmd)
  end
  vim.cmd("botright 12new")
  local sent = false
  local job
  job = vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = cwd, on_stdout = function()
    -- Once the prompt is there, or it would be echoed above it.
    if sent then return end
    sent = true
    vim.defer_fn(function() pcall(vim.fn.chansend, job, cmd) end, 150)
  end })
  shell = { buf = vim.api.nvim_get_current_buf(), job = job, cwd = cwd }
  vim.api.nvim_create_autocmd("TermClose", { buffer = shell.buf, once = true, callback = function() shell = nil end })
  vim.cmd.startinsert()
  vim.notify("The command is typed and waits for you: <CR> runs it, <Esc><Esc> leaves the terminal. Then look again with "
    .. ":NoetherVim language.", vim.log.levels.INFO, { title = "NoetherVim" })
end

--- Open a file, or begin it with `lines` in a buffer you can still drop.
---@param file { path: string, lines?: string[] }
function M.open_file(file)
  if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= file.path then vim.cmd.edit(vim.fn.fnameescape(file.path)) end
  if not file.lines then return end
  local empty = vim.api.nvim_buf_line_count(0) == 1 and vim.api.nvim_get_current_line() == ""
  vim.api.nvim_buf_set_lines(0, empty and 0 or -1, -1, false, file.lines)
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
  vim.notify(("Nothing is saved yet: :w keeps it. %sta runs the tests."):format(vim.g.mapleader))
end

---@class noethervim.CardLine
---@field text string
---@field marks? { [1]: integer, [2]: integer, [3]: string }[]  first column, last column, highlight
---@field act? fun()  what <CR> does there

local WIDTH = 86 -- as narrow as the screen asks, set when the card opens

---@param title string
---@param where? string
---@param checks noethervim.Check[]
---@param lang noethervim.Language
---@param buf? integer
---@return noethervim.CardLine[]
local function render(title, where, checks, lang, buf)
  local path = buf and vim.api.nvim_buf_get_name(buf)
  local notice = require("noethervim.util.notice")
  local lines = {} ---@type noethervim.CardLine[]
  local function add(text, marks, act) lines[#lines + 1] = { text = text, marks = marks, act = act } end
  local head = " " .. title
  add(where and head .. (" "):rep(math.max(2, WIDTH - #head - #where - 1)) .. where or head, { { 0, #head, "Title" } })
  add("")

  for _, c in ipairs(checks) do
    local icon = ICON[c.state]
    local act, does, hint
    if c.bundles then
      does = c.does or "turn them on, after showing the change to your init.lua"
      act = function() require("noethervim.catalog.toggle").enable_all(c.bundles) end
    elseif c.cmd then
      does, hint = c.does or c.outside and "start a project here" or "do that in a terminal", c.cmd
      act = function() M.type_command(c.cmd --[[@as string]], c.cwd or path and vim.fs.dirname(path)) end
    elseif c.open then
      does, act = c.does, function() M.open_file(c.open) end
    elseif c.link then
      does, hint = c.does or "open the page", c.link
      act = function() vim.ui.open(c.link --[[@as string]]) end
    end
    for i, part in ipairs(notice.wrap(c.text, WIDTH - 18)) do
      if i == 1 then
        local left = (" %s %-13s "):format(icon[1], c.id)
        local text = left .. part
        add(text, { { 1, 1 + #icon[1], icon[2] } }, act)
      else
        add((" "):rep(17) .. part, nil, act)
      end
    end
    if does then
      local lead = (" "):rep(17) .. "<CR> " .. does .. (hint and ": " or "")
      add(lead .. (hint or ""), { { 17, 21, "Special" }, { #lead, #lead + #(hint or ""), "String" } }, act)
    end
  end

  local first = true
  for _, c in ipairs(checks) do
    for _, key in ipairs(c.keys or {}) do
      if first then
        first = false
        add("")
        add(" Keys, in your file", { { 0, 19, "Title" } })
      end
      add(("   %-13s %s"):format(key[1], key[2]), { { 3, 3 + #key[1], "Special" } }, function()
        vim.api.nvim_feedkeys(vim.keycode(key[1]), "m", false)
      end)
    end
  end

  local absent, placed, bundle_on = false, false, true
  for _, c in ipairs(checks) do
    absent = absent or c.absent == true
    placed = placed or ((c.id == "project" or c.id == "environment") and not c.outside)
    for _, key in ipairs(c.bundles or {}) do
      if vim.startswith(key, "languages.") then bundle_on = false end
    end
  end
  if absent then
    add("")
    add("   Once it is installed, start Neovim from a new terminal and look here again.")
  elseif not placed then
    local start = lang.start(path and vim.fs.dirname(path))
    add("")
    add(" A new project", { { 0, 14, "Title" } })
    if start.new then
      local lead = ("   <CR> in a terminal: %s"):format(start.new)
      add(lead, { { 3, 7, "Special" }, { 23, #lead, "String" } }, function() M.type_command(start.new --[[@as string]]) end)
      if start.open then add("   then open " .. start.open, { { 0, 13 + #start.open, "Comment" } }) end
    end
    if start.help then
      local lead = "   :help " .. start.help
      add(lead .. "   has the file to begin with", { { 3, #lead, "String" } }, function() vim.cmd.help(start.help) end)
    end
    add("   " .. start.link, { { 3, 3 + #start.link, "Underlined" } }, function() vim.ui.open(start.link) end)
  end

  local function list(heading, entries, act)
    add("")
    add(" " .. heading, { { 0, #heading + 1, "Title" } })
    for _, entry in ipairs(entries) do
      local text = ("   %-31s %s"):format(entry[1], entry[2])
      local is_link = entry[2]:find("^https://") ~= nil
      add(text, { is_link and { 35, #text, "Underlined" } or { 3, 3 + #entry[1], "Special" } }, function() act(entry) end)
    end
  end
  -- Some belong to a server this project may not use.
  local commands = buf and bundle_on and not absent and vim.api.nvim_buf_call(buf, function()
    return vim.tbl_filter(function(entry) return vim.fn.exists(entry[1]:match("^%S+")) == 2 end, lang.commands or {})
  end) or {}
  if #commands > 0 then
    list("More commands", commands, function(entry) vim.api.nvim_feedkeys(entry[1], "n", false) end)
  end
  list("Learn " .. lang.name, lang.learn, function(entry) vim.ui.open(entry[2]) end)
  return lines
end

---@param lang noethervim.Language
---@param buf? integer  the file it is about; without one, how to begin
local function open(lang, buf)
  local path = buf and vim.api.nvim_buf_get_name(buf) or nil
  if path == "" then path, buf = nil, nil end
  local float = vim.api.nvim_create_buf(false, true)
  vim.bo[float].bufhidden = "wipe"
  local win ---@type integer?
  local lines = {} ---@type noethervim.CardLine[]
  WIDTH = math.min(96, vim.o.columns - 6)

  local function show(checks)
    if not vim.api.nvim_buf_is_valid(float) then return end
    lines = render(lang.name, path and vim.fn.fnamemodify(path, ":~:."), checks, lang, buf)
    vim.bo[float].modifiable = true
    vim.api.nvim_buf_set_lines(float, 0, -1, false, vim.tbl_map(function(l) return l.text end, lines))
    vim.bo[float].modifiable = false
    vim.api.nvim_buf_clear_namespace(float, ns, 0, -1)
    for i, line in ipairs(lines) do
      for _, m in ipairs(line.marks or {}) do
        vim.api.nvim_buf_set_extmark(float, ns, i - 1, m[1], { end_col = math.min(m[2], #line.text), hl_group = m[3] })
      end
    end
    local width, height = WIDTH + 2, 0
    for _, line in ipairs(lines) do height = height + math.max(1, math.ceil(vim.fn.strdisplaywidth(line.text) / width)) end
    height = math.min(height, vim.o.lines - 6)
    local place = { relative = "editor", width = width, height = height,
      row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1), col = math.floor((vim.o.columns - width) / 2) }
    if win and vim.api.nvim_win_is_valid(win) then return vim.api.nvim_win_set_config(win, place) end
    win = vim.api.nvim_open_win(float, true, vim.tbl_extend("error", place, { style = "minimal", border = "rounded",
      title = " NoetherVim language ", title_pos = "center",
      footer = " <CR> do what the line says   r look again   q close ", footer_pos = "center" }))
    vim.wo[win].cursorline, vim.wo[win].wrap = true, true
    -- A float's background is often the cursor line's too.
    vim.wo[win].winhighlight = "CursorLine:Visual"
    -- On the first line that has something to do.
    for i, line in ipairs(lines) do
      if line.act then vim.api.nvim_win_set_cursor(win, { i, 0 }); break end
    end
  end

  local function look()
    if buf then return require("noethervim.inspect.language_check").file(buf, lang, show) end
    show({ lang.toolchain() })
  end
  local function close()
    if win and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function key(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { buf = float, nowait = true, desc = desc }) end
  key("<CR>", function()
    local line = lines[vim.api.nvim_win_get_cursor(0)[1]]
    if not (line and line.act) then return end
    close()
    line.act()
  end, "do what the line says")
  key("r", look, "look again")
  key("q", close, "close")
  key("<Esc>", close, "close")
  look()
end

--- The names `:NoetherVim language` completes, as one types them.
---@return table<string, noethervim.Language>
local function by_name()
  local out = {}
  for name, lang in pairs(require("noethervim.language").all()) do
    for _, part in ipairs(vim.split(name:lower(), "/")) do out[part] = lang end
  end
  return out
end

---@return string[]
function M.names()
  local names = vim.tbl_keys(by_name())
  table.sort(names)
  return names
end

---@param name? string  a language; the one of the current file by default
function M.language(name)
  if name then
    local lang = by_name()[name:lower()]
    if lang then return open(lang) end
    return vim.notify(("No language %q here. There are: %s"):format(name, table.concat(M.names(), ", ")), vim.log.levels.WARN)
  end
  local buf = vim.api.nvim_get_current_buf()
  local language = require("noethervim.language")
  -- From a terminal or a panel: the file beside it.
  if vim.bo[buf].buftype ~= "" then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(win)
      if vim.bo[b].buftype == "" and language.get(vim.bo[b].filetype) then buf = b break end
    end
  end
  local lang = vim.bo[buf].buftype == "" and language.get(vim.bo[buf].filetype)
  if lang then return open(lang, buf) end
  local ft = vim.bo[buf].buftype == "" and vim.bo[buf].filetype or ""
  local key, on = nil, nil
  if ft ~= "" then key, on = language.bundle(ft) end
  if key and not on then return require("noethervim.catalog.toggle").enable_all({ key }) end
  if key then return vim.notify(("The %s bundle is on. :NoetherVim bundles shows what it has."):format(key:match("[^.]+$"))) end
  if ft ~= "" then
    return vim.notify(("NoetherVim has no setup of its own for %s. Highlighting, a language server and a formatter may "
      .. "still work: :checkhealth vim.lsp, :ConformInfo."):format(ft))
  end
  local all = language.all()
  local names = vim.tbl_keys(all)
  table.sort(names)
  vim.ui.select(names, { prompt = "Which language?" }, function(choice) if choice then open(all[choice]) end end)
end

return M
