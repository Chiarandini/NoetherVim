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
  vim.notify((finish and "Type the library's name, then press `<CR>`." or "`<CR>` runs the command,")
    .. " `<Esc><Esc>` leaves the terminal.", vim.log.levels.INFO, { title = "NoetherVim" })
end

--- Open a file, or begin it with `lines` in a buffer you can still drop.
---@param file { path: string, lines?: string[]|(fun(): string[]), say?: string }
function M.open_file(file)
  if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= file.path then vim.cmd.edit(vim.fn.fnameescape(file.path)) end
  if not file.lines then return end
  -- Saving makes its directory too, and dropping the buffer leaves nothing.
  vim.api.nvim_create_autocmd("BufWritePre", { buffer = 0, once = true,
    callback = function() vim.fn.mkdir(vim.fs.dirname(file.path), "p") end })
  local empty = vim.api.nvim_buf_line_count(0) == 1 and vim.api.nvim_get_current_line() == ""
  local lines = file.lines
  if type(lines) == "function" then lines = lines() end ---@cast lines string[]
  vim.api.nvim_buf_set_lines(0, empty and 0 or -1, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
  vim.notify(require("noethervim.util").shown("Not saved yet. " .. (file.say or "Run `:w` to save it, then press `<Leader>ta` to run the tests.")))
end

---@class noethervim.CardLine
---@field text string
---@field marks? { [1]: integer, [2]: integer, [3]: string }[]  first column, last column, highlight
---@field act? fun()  what <CR> does there
---@field button? boolean  one of the stops of the Tab key
---@field first? boolean  the cursor begins here
---@field key? string  the key it is about
---@field full? string[]  what had to be cut, or the whole command and where it runs

local WIDTH = 86 -- as narrow as the screen asks, set when the card opens

--- `what` in `room` columns. A path is cut at its start, since its end says
--- what it is.
---@param what string
---@param room integer
---@return string
function M.fit(what, room)
  local words = vim.split(what, " ")
  local over = function() return vim.fn.strdisplaywidth(table.concat(words, " ")) > room end
  while over() do
    local longest, short
    for i, word in ipairs(words) do
      local rest = word:find("^[%w_./~:@+…-]+$") and word:gsub("^…/", ""):match("^/?[^/]+/(.*[^/].*)$")
      if rest and (not longest or #word > #words[longest]) then longest, short = i, "…/" .. rest end
    end
    if not longest then break end
    words[longest] = short
  end
  what = table.concat(words, " ")
  if vim.fn.strdisplaywidth(what) <= room then return what end
  return vim.fn.strcharpart(what, 0, room - 1) .. "…"
end

--- The key that asks for more about what is under the cursor: `K`, or the one
--- you gave its work to when you put something else on `K`.
---@param buf? integer  the file the card is about
---@return string lhs
function M.more_key(buf)
  local own = buf and vim.api.nvim_buf_get_keymap(buf, "n") or {}
  local maps = vim.list_extend(vim.list_slice(own), vim.api.nvim_get_keymap("n"))
  --- 2: it is hover. 1: it says so.
  local function hovers(m)
    local rhs = m.rhs or ""
    if m.callback == vim.lsp.buf.hover or rhs == "K" or rhs:find("lsp.buf.hover", 1, true) then return 2 end
    local desc = (m.desc or ""):lower()
    return desc:find("%f[%w]hover%f[%W]") and not desc:find("debug") and not desc:find("dap") and 1 or 0
  end
  local moved, best, sure = false, nil, 0
  for _, m in ipairs(maps) do
    local how = hovers(m)
    if m.lhs == "K" then
      if how > 0 then return "K" end
      moved = true
    elseif how > sure then
      best, sure = m.lhs, how
    end
  end
  return moved and best or "K"
end

--- The bundles as one speaks of them.
--- What a language is used with, and can do without: never called missing.
local EXTRA = { tests = true, debug = true }
local CALLED = { ["task-runner"] = "runner", test = "testing", debug = "debugging" }

--- What a button is called when its check does not say.
---@param c noethervim.CheckButton
---@return string
function M.verb(c)
  if not c.cmd then return c.type and "Add a library" or "Open the page" end
  if c.cmd:find("install") or c.cmd:find("%f[%a]add%f[%A]") then return "Install" end
  if c.cmd:find("sync") or c.cmd:find("venv") then return "Create it" end
  if c.cmd:find("^cmake") then return "Configure" end
  return "Run"
end

local function open_link(link) return function() vim.ui.open(link) end end

--- The card of a language nothing describes: what to do about that.
---@param ft string
---@return noethervim.CardLine[]
local function blank(ft)
  local lines = { { text = "" } }
  local _, why = require("noethervim.language.load").get(ft)
  local says = why and ("lua/languages/%s.lua is not used: %s"):format(ft, why) or "NoetherVim has no setup for " .. ft
  for _, part in ipairs(require("noethervim.util.notice").wrap(says, WIDTH - 4)) do
    lines[#lines + 1] = { text = "  " .. part, marks = { { 0, 2 + #part, "DiagnosticWarn" } } }
  end
  lines[#lines + 1] = { text = "" }
  for i, c in ipairs(require("noethervim.inspect.language_plugins").begin(ft)) do
    local does, what = "[" .. c.does .. "]", c.what or (":help " .. c.help)
    local left = ("    %-21s"):format(does)
    lines[#lines + 1] = { text = left .. what, marks = { { 4, 4 + #does, "Special" }, { #left, #left + #what, "Comment" } },
      button = true, first = i == 1,
      act = function() if c.open then M.open_file(c.open) else vim.cmd.help(c.help) end end }
  end
  lines[#lines + 1] = { text = "" }
  return lines
end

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
  --- Something to press: what it does in brackets, and with what.
  ---@param before { [1]: string, [2]: string? }[]
  ---@param does string
  ---@param what? string
  ---@param act fun()
  local function button(before, does, what, act)
    add(vim.list_extend(before, { { "[" .. does .. "]", "Special" }, { "  " .. (what or ""), "Comment" } }), act)
    lines[#lines].button = true
  end
  local UNDER = (" "):rep(19)
  --- A key or a command, what it does, and with what.
  ---@param whole? noethervim.CheckCommand
  local function row(lhs, does, what, act, whole)
    local left = ("      %-12s "):format(lhs)
    local middle = ("%-42s "):format(does)
    local room = WIDTH - vim.fn.strdisplaywidth(left .. middle) - 1
    local short = what and M.fit(what, room)
    add({ { left, "Special" }, { middle }, { short or "", "Comment" } }, act)
    lines[#lines].key = lhs
    lines[#lines].full = whole and { whole.cmd, "in " .. vim.fn.fnamemodify(whole.cwd, ":~") } or short ~= what and { what } or nil
  end

  --- What can be done about a check, as a button under it.
  ---@param c noethervim.CheckButton
  ---@param first? boolean
  local function offer(c, first)
    local what, act
    if c.cmd then
      what, act = c.cmd, function() M.type_command(c.cmd --[[@as string]], c.cwd or dir) end
    elseif c.type then
      what, act = c.type .. "...", function() M.type_command(c.type --[[@as string]], c.cwd or dir, "finish") end
    elseif c.open then
      act = function() M.open_file(c.open --[[@as table]]) end
    elseif c.ex then
      act = function() vim.cmd(c.ex) end
    elseif c.help then
      what, act = ":help " .. c.help, function() vim.cmd.help(c.help) end
    elseif c.link then
      what, act = c.link:gsub("^https://", ""):gsub("/$", ""), open_link(c.link)
    else
      return
    end
    button({ { UNDER } }, c.does or M.verb(c), c.what or what, act)
    lines[#lines].first = first
  end
  --- The line of a check, and what puts it right.
  ---@param c noethervim.Check
  local function status(c)
    local icon, text = ICON[c.state], c.text
    -- The command is on the button below.
    local at = c.cmd and text:find("`" .. c.cmd .. "`", 1, true)
    if at then
      text = text:sub(1, at - 1)
      text = text:match("^(.*%.) ") or text:gsub("[:%s]+$", "")
    end
    text = text:gsub("`", "")
    for i, part in ipairs(wrap(text, WIDTH - 20)) do
      add(i == 1 and { { "    " }, icon, { " " }, { ("%-12s "):format(c.id), "Title" }, { part } } or { { UNDER .. part } })
    end
    if c.outside then return end
    local last = #lines
    offer(c --[[@as noethervim.CheckButton]], c.state == "missing")
    if c.state == "missing" and #lines == last then lines[last].first = true end
  end

  local bundles ---@type { key: string, name: string, desc: string, state: "on"|"off"|"restart", optional: boolean }[]?
  local absent = false
  for _, c in ipairs(checks) do
    bundles, absent = bundles or c.list, absent or c.absent == true
  end
  -- With its own bundle on, the language is set up, and the rest is an offer.
  if vim.iter(bundles or {}):any(function(b) return b.state == "on" and b.key:find("^languages%.") ~= nil end) then
    bundles = vim.tbl_map(function(b)
      return vim.tbl_extend("force", b, { optional = b.optional or b.state == "off" })
    end, bundles)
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
  local missing, waiting, without_extra, alone = {}, {}, {}, false
  for _, c in ipairs(parts) do
    if c.state == "missing" and EXTRA[c.id] then
      c.state = "note"
      without_extra[#without_extra + 1] = c.id
    end
    if c.state == "missing" then missing[#missing + 1] = c.id end
    alone = alone or c.outside == true
    if c.state == "waiting" and c.text ~= "..." then waiting[#waiting + 1] = c.id end
  end
  add({ { "" } })
  if #missing > 0 and (absent or without ~= "off") then
    add({ { "  Missing: " .. table.concat(missing, ", "), "DiagnosticError" } })
  elseif #wanted > 0 or restart then
    add({ { "  " .. (without == "off" and lang.name .. " is not turned on"
      or restart and "Restart Neovim to load what you turned on" or "Not all of it is turned on"), "DiagnosticWarn" } })
  elseif #waiting > 0 then
    add({ { "  Not ready yet: " .. table.concat(waiting, ", "), "DiagnosticWarn" } })
  elseif buf then
    add({ { (alone and "  This file runs by itself" or "  Everything is in place")
      .. (#without_extra > 0 and ", except: " .. table.concat(without_extra, ", ") or ""), "DiagnosticOk" } })
  end
  if #wanted > 1 then
    local names = vim.tbl_map(function(b) return CALLED[b.name] or b.name end, wanted)
    add({ { "  Press " }, { "<CR>", "Special" }, { (" on this line to turn on %d bundles: %s."):format(#wanted, table.concat(names, ", ")) } },
      enable(wanted))
    lines[#lines].button = true
  end
  add({ { "" } })

  --- How to begin a project, under the line that says there is none.
  ---@param c noethervim.Check
  local function begin(c)
    local start = lang.start(dir)
    if c.cmd then offer({ does = "Start one here", cmd = c.cmd, cwd = c.cwd }, c.state == "missing") end
    if start.new then
      offer({ does = "Start one in a new folder", cmd = start.new, cwd = dir })
      if start.open then add({ { UNDER .. "  then open " .. start.open, "Comment" } }) end
    end
    if start.help then offer({ does = "See an example to copy", help = start.help }) end
    offer({ does = "Read how it works", link = start.link })
  end
  --- A bundle that is off, in one line.
  local function bundle(b, id)
    local desc = b.desc:gsub("%s*%b()", ""):gsub("^[^:]+:%s+", "")
    if b.state == "restart" then
      add({ { "    " }, ICON.waiting, { " " }, { ("%-12s "):format(id), "Title" }, { "on after a restart" } })
    else
      button({ { "    " }, b.optional and ICON.note or ICON.off, { " " }, { ("%-12s "):format(id), "Title" } }, "Turn on",
        desc .. (b.optional and " (optional)" or ""), enable({ b }))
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
      row(key[1], key[2], key[3], function() vim.api.nvim_feedkeys(vim.keycode(key[1]), "m", false) end, key[4])
    end
    for _, b in ipairs(c.buttons or {}) do offer(b) end
    if c.absent then add({ { UNDER .. "Then restart Neovim from a new terminal.", "Comment" } }) end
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
  if #lang.learn > 0 then heading("Learn " .. lang.name) end
  for _, entry in ipairs(lang.learn) do
    add({ { ("    %-31s "):format(entry[1]) }, { (entry[2]:gsub("^https://", ""):gsub("/$", "")), "Underlined" } }, open_link(entry[2]))
  end
  return lines
end

---@param lang? noethervim.Language
---@param buf? integer  the file it is about; without one, how to begin
---@param ft? string  in place of `lang`, for a filetype nothing describes
local function open(lang, buf, ft)
  local path = buf and vim.api.nvim_buf_get_name(buf) or nil
  if path == "" then path, buf = nil, nil end
  local float = vim.api.nvim_create_buf(false, true)
  vim.bo[float].bufhidden = "wipe"
  local win, at ---@type integer?, integer?
  local lines = {} ---@type noethervim.CardLine[]
  WIDTH = math.min(lang and 96 or 64, vim.o.columns - 6)

  local more = M.more_key(buf)
  local opened, last = {}, nil ---@type table<string, boolean?>, noethervim.Check[]?

  local function show(checks)
    if not vim.api.nvim_buf_is_valid(float) then return end
    last, lines = checks, {}
    local has_more = false
    for _, line in ipairs(lang and render(checks, lang, buf, function() M.open_card(lang, buf) end) or blank(ft --[[@as string]])) do
      lines[#lines + 1] = line
      has_more = has_more or line.full ~= nil
      if line.full and opened[line.key] then
        for _, text in ipairs(line.full) do
          for _, part in ipairs(require("noethervim.util.notice").wrap(text, WIDTH - 20)) do
            part = (" "):rep(19) .. part
            lines[#lines + 1] = { text = part, marks = { { 0, #part, "Comment" } }, key = line.key }
          end
        end
      end
    end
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
      row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1), col = math.floor((vim.o.columns - width) / 2),
      border = "rounded", footer_pos = "center", footer = (" <CR> select   <Tab> next%s   r refresh   q close ")
        :format(has_more and ("   %s full command"):format(require("noethervim.util").key(more)) or "") }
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
    win = vim.api.nvim_open_win(float, true, vim.tbl_extend("error", place, { style = "minimal",
      title = (" %s%s "):format(lang and lang.name or ft, path and " · " .. vim.fn.fnamemodify(path, ":~:.") or ""), title_pos = "center" }))
    vim.wo[win].cursorline, vim.wo[win].wrap = true, true
    -- A float's background is often the cursor line's too.
    vim.wo[win].winhighlight = "CursorLine:Visual"
    settle()
  end

  local function look()
    if not lang then
      -- Put right since the card opened.
      local now = require("noethervim.language").described(ft --[[@as string]])
      if not now then return show({}) end
      if win and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
      return M.open_card(now, buf)
    end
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
  end, "select")
  --- To the next button, or the one before, and around.
  local function go(by)
    local at, n = vim.api.nvim_win_get_cursor(0)[1], #lines
    for i = 1, n do
      local to = (at - 1 + by * i) % n + 1
      if lines[to].button then return vim.api.nvim_win_set_cursor(0, { to, 0 }) end
    end
  end
  key("<Tab>", function() go(1) end, "next")
  key("<S-Tab>", function() go(-1) end, "previous")
  key("r", look, "refresh")
  key(more, function()
    local at_line = vim.api.nvim_win_get_cursor(0)[1]
    local name = lines[at_line] and lines[at_line].key
    if not name or not last then return end
    opened[name] = not opened[name] or nil
    show(last)
    -- From one of the lines that are gone now: to the one they were about.
    for i, line in ipairs(lines) do
      if line.key == name then return vim.api.nvim_win_set_cursor(0, { i, 0 }) end
    end
  end, "full command")
  -- A server that starts late changes what the card says of itself, and of
  -- what goes through it.
  if buf and lang then
    local kinds = require("noethervim.inspect.language_check").kinds()
    local function state()
      local now = { #vim.lsp.get_clients({ bufnr = buf }) } ---@type (string|integer)[]
      for _, kind in ipairs(kinds) do now[#now + 1] = tostring((require("noethervim.language").ready(kind, buf))) end
      now[#now + 1] = tostring((require("noethervim.language").parser(vim.bo[buf].filetype)))
      return table.concat(now, " ")
    end
    local before = state()
    local function again()
      if not vim.api.nvim_buf_is_valid(float) or not vim.api.nvim_buf_is_valid(buf) then return end
      local now = state()
      if now ~= before then
        before = now
        look()
      end
      vim.defer_fn(again, 1000)
    end
    vim.defer_fn(again, 1000)
  end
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
      if vim.bo[b].buftype == "" and language.described(vim.bo[b].filetype) then buf = b break end
    end
  end
  local lang = vim.bo[buf].buftype == "" and language.described(vim.bo[buf].filetype)
  if lang then return open(lang, buf) end
  local ft = vim.bo[buf].buftype == "" and vim.bo[buf].filetype or ""
  local key, on = nil, nil
  if ft ~= "" then key, on = language.bundle(ft) end
  if key and not on then return require("noethervim.catalog.toggle").enable_all({ key }) end
  if key then return vim.notify(("The %s bundle is on. `:NoetherVim bundles` shows what it has."):format(key:match("[^.]+$"))) end
  if ft ~= "" then return open(nil, buf, ft) end
  local all = language.all()
  local names = vim.tbl_keys(all)
  table.sort(names)
  vim.ui.select(names, { prompt = "Which language?" }, function(choice) if choice then open(all[choice]) end end)
end

return M
