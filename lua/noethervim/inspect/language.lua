--- :NoetherVim language: for the language of this file, what is there, what
--- is missing and the next step, and where to learn it.

local M = {}

local ICON = { ok = { "✓", "DiagnosticOk" }, missing = { "✗", "DiagnosticError" },
  waiting = { "…", "DiagnosticWarn" }, note = { "·", "Comment" },
  off = { "○", "DiagnosticWarn" } }
local ns = vim.api.nvim_create_namespace("noethervim.language")

--- A terminal below with `cmd` typed and not run: you read it, and <CR> is
--- yours to press.
local shell ---@type { buf: integer, job: integer, cwd: string? }?

---@param cmd string
---@param cwd? string
---@param finish? "finish"  the command is yours to finish
function M.type_command(cmd, cwd, finish)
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
  vim.notify((finish and "The command is begun: type the name after it. `<CR>` runs it," or "The command is typed and waits for you: `<CR>` runs it,")
    .. " `<Esc><Esc>` leaves the terminal. Then look again with "
    .. "`:NoetherVim language`.", vim.log.levels.INFO, { title = "NoetherVim" })
end

--- Open a file, or begin it with `lines` in a buffer you can still drop.
---@param file { path: string, lines?: string[] }
function M.open_file(file)
  if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= file.path then vim.cmd.edit(vim.fn.fnameescape(file.path)) end
  if not file.lines then return end
  local empty = vim.api.nvim_buf_line_count(0) == 1 and vim.api.nvim_get_current_line() == ""
  vim.api.nvim_buf_set_lines(0, empty and 0 or -1, -1, false, file.lines)
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
  vim.notify(require("noethervim.util").shown("Nothing is saved yet: `:w` keeps it. `<Leader>ta` runs the tests."))
end

---@class noethervim.CardLine
---@field text string
---@field marks? { [1]: integer, [2]: integer, [3]: string }[]  first column, last column, highlight
---@field act? fun()  what <CR> does there
---@field first? boolean  the cursor begins here

local WIDTH = 86 -- as narrow as the screen asks, set when the card opens

local function open_link(link) return function() vim.ui.open(link) end end

--- The card: a mark for each part of the setup, with its keys below it.
---@param checks noethervim.Check[]
---@param lang noethervim.Language
---@param buf? integer
---@param again fun()  opens the card once more
---@return noethervim.CardLine[]
local function render(checks, lang, buf, again)
  local path = buf and vim.api.nvim_buf_get_name(buf)
  local dir = path and vim.fs.dirname(path)
  local wrap = require("noethervim.util.notice").wrap
  local lines = {} ---@type noethervim.CardLine[]

  --- A line of `{ text, highlight }` parts.
  ---@param parts { [1]: string, [2]: string? }[]
  ---@param act? fun()
  local function add(parts, act)
    local text, marks = "", {}
    for _, part in ipairs(parts) do
      if part[2] then marks[#marks + 1] = { #text, #text + #part[1], part[2] } end
      text = text .. part[1]
    end
    lines[#lines + 1] = { text = text, marks = marks, act = act }
  end
  local function heading(text, beside)
    add({ { "" } })
    add({ { "  " .. text, "Title" }, beside and { "   " .. beside, "Comment" } or nil })
  end
  --- What <CR> does, under the line it belongs to.
  local function offer(indent, does, what, act)
    add({ { (" "):rep(indent) }, { "<CR>", "Special" }, { " " .. does .. (what and ": " or "") }, { what or "", "String" } }, act)
  end
  --- A key or a command, what it does, and with what.
  local function row(lhs, does, what, act)
    local left = ("      %-12s "):format(lhs)
    local middle = ("%-42s "):format(does)
    local room = WIDTH - vim.fn.strdisplaywidth(left .. middle) - 1
    if what and vim.fn.strdisplaywidth(what) > room then what = vim.fn.strcharpart(what, 0, room - 1) .. "…" end
    add({ { left, "Special" }, { middle }, { what or "", "Comment" } }, act)
  end

  ---@param c noethervim.Check
  local function action(c)
    if c.cmd then
      return c.does or "in a terminal", c.cmd, function() M.type_command(c.cmd --[[@as string]], c.cwd or dir) end
    elseif c.link then
      return c.does or "open", c.link, open_link(c.link)
    end
  end
  --- A line that does something itself, and says so: among keys for the file,
  --- a bare <CR> reads as one of them.
  ---@param c noethervim.Check
  ---@param rest { [1]: string, [2]: string? }[]
  ---@param act fun()
  local function here(c, rest, act)
    add(vim.list_extend({ { "    " }, ICON[c.state], { " " }, { ("%-12s "):format(c.id), "Title" }, { "<CR>", "Special" },
      { " on this line " } }, rest), act)
  end
  ---@param c noethervim.Check
  local function status(c)
    local icon = ICON[c.state]
    if c.open then return here(c, { { c.text } }, function() M.open_file(c.open --[[@as table]]) end) end
    local does, what, act = action(c)
    for i, part in ipairs(wrap(c.text, WIDTH - 20)) do
      add(i == 1 and { { "    " }, icon, { " " }, { ("%-12s "):format(c.id), "Title" }, { part } }
        or { { (" "):rep(19) .. part } }, act)
      if i == 1 and c.state == "missing" then lines[#lines].first = true end
    end
    if does and not c.outside then offer(19, does, what, act) end
    if c.type then
      here(c, { { "begins " }, { c.type .. "...", "String" }, { ("   (%s, for example)"):format(c.example), "Comment" } },
        function() M.type_command(c.type --[[@as string]], c.cwd or dir, "finish") end)
    end
  end

  local bundles ---@type { key: string, name: string, desc: string, state: "on"|"off"|"restart", optional: boolean }[]?
  local absent = false
  for _, c in ipairs(checks) do
    bundles, absent = bundles or c.list, absent or c.absent == true
  end
  local off = vim.tbl_filter(function(b) return b.state ~= "on" end, bundles or {})
  local wanted = vim.tbl_filter(function(b) return b.state == "off" and not b.optional end, off)
  local restart, without = false, nil ---@type boolean, string?
  -- `without`: how the language's own bundle stands, when it is not on.
  for _, b in ipairs(off) do
    restart = restart or b.state == "restart"
    if b.key:find("^languages%.") then without = b.state end
  end

  -- What stands on the card, in order: a check, or a bundle that is off in
  -- the place of what it would bring.
  local parts = {} ---@type noethervim.Check[]
  local run ---@type noethervim.Check?
  for _, c in ipairs(checks) do
    -- Its bundle brings the server and the formatter: no use asking after them before.
    local later = without and (c.id == "server" or c.id == "format") and c.state ~= "ok"
    if c.id == "run project" and run and run.keys and c.keys then
      -- One part, two keys.
      run.keys = vim.list_extend(vim.list_slice(run.keys), c.keys)
    elseif not c.list and not later then
      c = vim.tbl_extend("force", {}, c) --[[@as noethervim.Check]]
      parts[#parts + 1] = c
      if c.id == "run" then run = c end
    end
  end
  if not buf then parts[#parts + 1] = { id = "project", state = "note", text = "how to begin", outside = true } end
  local function enable(list)
    return function() require("noethervim.catalog.toggle").enable_all(vim.tbl_map(function(b) return b.key end, list), again) end
  end

  -- In a word, first.
  local missing, waiting = {}, {}
  for _, c in ipairs(parts) do
    if c.state == "missing" then missing[#missing + 1] = c.id end
    if c.state == "waiting" and c.text ~= "..." then waiting[#waiting + 1] = c.id end
  end
  add({ { "" } })
  if #missing > 0 and (absent or without ~= "off") then
    add({ { "  Missing: " .. table.concat(missing, ", "), "DiagnosticError" } })
  elseif #wanted > 0 or restart then
    add({ { "  " .. (without == "off" and lang.name .. " is not turned on"
      or restart and "Quit Neovim and start it again to load what you turned on" or "Not all of it is turned on"), "DiagnosticWarn" } })
  elseif #waiting > 0 then
    add({ { "  Not ready yet: " .. table.concat(waiting, ", "), "DiagnosticWarn" } })
  elseif buf then
    add({ { "  Everything is in place", "DiagnosticOk" } })
  end
  if #wanted > 1 then
    offer(2, ("turn on all %d bundles that are off, after showing the change to your init.lua"):format(#wanted), nil, enable(wanted))
  end
  add({ { "" } })

  --- How to begin a project, under the line that says there is none.
  ---@param c noethervim.Check
  local function begin(c)
    local start = lang.start(dir)
    if c.cmd then
      local _, what, act = action(c)
      offer(19, "start one in this folder", what, act)
    end
    if start.new then
      offer(19, "start one in a new folder", start.new, function() M.type_command(start.new --[[@as string]], dir) end)
      if start.open then add({ { (" "):rep(24) .. "and then open " .. start.open, "Comment" } }) end
    end
    if start.help then offer(19, "the file to begin with", ":help " .. start.help, function() vim.cmd.help(start.help) end) end
    offer(19, "how it works", start.link, open_link(start.link))
  end
  --- A bundle that is off, in one line.
  local function bundle(b, id)
    local desc = b.desc:gsub("%s*%b()", ""):gsub("^[^:]+:%s+", "")
    if b.state == "restart" then
      add({ { "    " }, ICON.waiting, { " " }, { ("%-12s "):format(id), "Title" }, { "on, once you quit Neovim and start it again" } })
    else
      add({ { "    " }, b.optional and ICON.note or ICON.off, { " " }, { ("%-12s "):format(id), "Title" }, { "<CR>", "Special" },
        { " turn on: " }, { desc .. (b.optional and " (optional)" or ""), "Comment" } }, enable({ b }))
    end
  end

  -- A part with lines of its own below it has room around it.
  local roomy = false
  local function room(wide)
    if (wide or roomy) and lines[#lines].text ~= "" then add({ { "" } }) end
    roomy = wide
  end
  for i, c in ipairs(parts) do
    room((c.keys or c.outside) and true or false)
    status(c)
    if c.outside then begin(c) end
    for _, key in ipairs(c.keys or {}) do
      row(key[1], key[2], key[3], function() vim.api.nvim_feedkeys(vim.keycode(key[1]), "m", false) end)
    end
    if c.absent then add({ { (" "):rep(19) .. "Then start Neovim from a new terminal.", "Comment" } }) end
    if i == 1 then
      for _, b in ipairs(off) do
        if b.key:find("^languages%.") then bundle(b, b.name) end
      end
    end
  end
  for i, b in ipairs(vim.tbl_filter(function(b) return not b.key:find("^languages%.") end, off)) do
    if i == 1 then room(false) end
    bundle(b, b.name)
  end

  -- Some belong to a server this project may not use.
  local commands = buf and not absent and vim.api.nvim_buf_call(buf, function()
    return vim.tbl_filter(function(entry) return vim.fn.exists(entry[1]:match("^%S+")) == 2 end, lang.commands or {})
  end) or {}
  if #commands > 0 then
    heading("More commands")
    for _, entry in ipairs(commands) do
      add({ { ("    %-31s "):format(entry[1]), "Special" }, { entry[2] } }, function() vim.api.nvim_feedkeys(entry[1], "n", false) end)
    end
  end
  heading("Learn " .. lang.name)
  for _, entry in ipairs(lang.learn) do
    add({ { ("    %-31s "):format(entry[1]) }, { (entry[2]:gsub("^https://", ""):gsub("/$", "")), "Underlined" } }, open_link(entry[2]))
  end
  return lines
end

---@param lang noethervim.Language
---@param buf? integer  the file it is about; without one, how to begin
local function open(lang, buf)
  local path = buf and vim.api.nvim_buf_get_name(buf) or nil
  if path == "" then path, buf = nil, nil end
  local float = vim.api.nvim_create_buf(false, true)
  vim.bo[float].bufhidden = "wipe"
  local win, at ---@type integer?, integer?
  local lines = {} ---@type noethervim.CardLine[]
  WIDTH = math.min(96, vim.o.columns - 6)

  local function show(checks)
    if not vim.api.nvim_buf_is_valid(float) then return end
    lines = render(checks, lang, buf, function() M.open_card(lang, buf) end)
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
    --- On what is missing, or the first line that has something to do. Until
    --- you move: the rest of the lines can still be on their way.
    local function settle()
      if not win or at and vim.api.nvim_win_get_cursor(win)[1] ~= at then return end
      local to ---@type integer?
      for i, line in ipairs(lines) do
        if line.first then to = i break end
        if line.act then to = to or i end
      end
      at = to or at
      if to then vim.api.nvim_win_set_cursor(win, { to, 0 }) end
    end
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_set_config(win, place)
      return settle()
    end
    win = vim.api.nvim_open_win(float, true, vim.tbl_extend("error", place, { style = "minimal", border = "rounded",
      title = (" %s%s "):format(lang.name, path and " · " .. vim.fn.fnamemodify(path, ":~:.") or ""), title_pos = "center",
      footer = " <CR> do what the line says   r look again   q close ", footer_pos = "center" }))
    vim.wo[win].cursorline, vim.wo[win].wrap = true, true
    -- A float's background is often the cursor line's too.
    vim.wo[win].winhighlight = "CursorLine:Visual"
    settle()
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

M.open_card = open
M.render = render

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
