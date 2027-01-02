--- Running the current file, and the project around it.
---
--- One answer to "what would run here?", for every key that asks: the float,
--- the task runner, a betterTerm terminal, the debugger. What each language
--- does is in noethervim.language, one file per language; the interpreters
--- below need nothing more than their name.
---
--- An answer can take a moment (CMake configures, poetry is asked where its
--- environment is), so `resolve()` calls back. `start()` is the whole of a
--- key press: save, resolve, ask when there are several answers, and hand
--- the command over.

local M = {}

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@param buf? integer
---@return integer
local function number(buf)
  if not buf or buf == 0 then return vim.api.nvim_get_current_buf() end
  return buf
end

---@alias noethervim.RunKind "file"|"project"

--- Languages where a file is the interpreter's argument, and a project has
--- no meaning that holds in general.
local INTERPRETERS = { lua = "lua", ruby = "ruby", julia = "julia", perl = "perl", php = "php", r = "Rscript",
  sh = "sh", bash = "bash", zsh = "zsh" }

--- Whether a file of this type is run by naming its interpreter.
---@param ft string
---@return boolean
function M.interpreted(ft) return INTERPRETERS[ft] ~= nil end

--- Every filetype with an answer of NoetherVim's or yours.
---@return string[]
function M.filetypes()
  local fts = vim.tbl_extend("keep", {}, INTERPRETERS, require("noethervim.language").files())
  local cfg = M.config()
  for _, kind in ipairs({ "file", "project" }) do
    for key in pairs(cfg[kind] or {}) do
      if not key:find("/", 1, true) then fts[key] = true end
    end
  end
  local list = vim.tbl_keys(fts)
  table.sort(list)
  return list
end

--- The `run` table of lua/config.lua.
---@return noethervim.RunConfig
function M.config() return require("noethervim.config").get().run or {} end

--- Whether a run of `kind` takes the cursor to its output, so that a program
--- asking for input gets it.
---@param kind noethervim.RunKind
---@return boolean
function M.focus(kind)
  local focus = M.config().focus
  if type(focus) == "table" then focus = focus[kind] end
  return focus ~= false
end

--- Where the program made from a single source file goes: the cache, one
--- directory for each source, never beside your file.
---@param path string
---@return string
function M.scratch(path)
  local dir = vim.fs.joinpath(vim.fn.stdpath("cache") --[[@as string]], "noethervim", "run", vim.fn.sha256(path):sub(1, 12))
  vim.fn.mkdir(dir, "p")
  return dir .. "/" .. vim.fn.fnamemodify(path, ":t:r")
end

-- ── Arguments ────────────────────────────────────────────────────────

local function args_file() return vim.fs.joinpath(vim.fn.stdpath("state") --[[@as string]], "noethervim", "run-args.json") end

local function read_args()
  local ok, all = pcall(vim.json.decode, project.read(args_file()) or "{}")
  return ok and type(all) == "table" and all or {}
end

--- What arguments are kept for: a program of the project, or the file when it
--- is in none.
---@param path string
---@param ft string
---@param program? string  a plan's `takes`; the project as a whole without one
---@return string
local function args_key(path, ft, program)
  local top = project.top(path, ft)
  return top and (program and top .. "#" .. program or top) or path
end

--- The arguments a program of `path`'s project is given, as you typed them.
---@param path string
---@param ft string
---@param program? string
---@return string
function M.args(path, ft, program)
  local args = read_args()[args_key(path, ft, program)]
  return type(args) == "string" and args or ""
end

--- A file as the program it is: its path in the project.
---@param path string
---@param ft string
---@return string
function M.itself(path, ft)
  local top = project.top(path, ft)
  return top and vim.fs.relpath(top, path) or vim.fs.basename(path)
end

--- Arguments as a program gets them, for a debugger, which takes a list. The
--- shell splits them, as it does for a run: quotes, `$HOME` and `*.txt` mean
--- the same in both.
---@param args string
---@param cwd? string
---@return string[]
function M.words(args, cwd)
  if args == "" then return {} end
  local r = vim.system({ "sh", "-c", "printf '%s\\0' " .. args }, { cwd = cwd, text = false }):wait(2000)
  local words = vim.split(r.stdout or "", "\0", { plain = true })
  words[#words] = nil
  return words
end

--- The program of the file or of its project. Where those are two, or one is
--- to be chosen, the reader is asked.
---@param ctx noethervim.RunContext
---@param buf integer
---@param done fun(program: string?)  nil when the project has one way to run, or none
local function program_of(ctx, buf, done)
  local function pick(choose) M.pick(ctx, choose, function(item) if item then done(item.plan.takes) end end) end
  M.resolve("file", buf, function(own)
    if own.choose then return pick(own.choose) end
    M.resolve("project", buf, function(whole)
      if not own.takes then
        if whole.choose then return pick(whole.choose) end
        return done(whole.takes)
      end
      local items = { { takes = own.takes, key = "<Leader>rf" } }
      for _, plan in ipairs(whole.choose and vim.tbl_map(function(i) return i.plan end, whole.choose.items) or { whole }) do
        -- The project runs the same program.
        if plan.takes == own.takes then return done(own.takes) end
        if plan.takes then table.insert(items, #items, { takes = plan.takes, key = "<Leader>rp" }) end
      end
      if #items == 1 then return done(own.takes) end
      vim.ui.select(items, { prompt = "Arguments for which program?", format_item = function(i)
        return require("noethervim.util").shown(("%s   (`%s`)"):format(vim.fs.basename(vim.trim(i.takes)), i.key))
      end }, function(item) if item then done(item.takes) end end)
    end)
  end)
end

--- Ask for them. Kept across sessions, and used by the debugger as well.
---@param buf? integer
function M.ask_args(buf)
  buf = number(buf)
  local ctx, err = M.context(buf)
  if not ctx then return vim.notify(require("noethervim.util").shown(err --[[@as string]]), vim.log.levels.WARN) end
  program_of(ctx, buf, function(program)
    local key = args_key(ctx.path, ctx.ft, program)
    local name = vim.fs.basename(program or key)
    vim.ui.input({ prompt = ("Arguments for %s: "):format(name), default = M.args(ctx.path, ctx.ft, program) }, function(input)
      if not input then return end
      input = vim.trim(input)
      local all = read_args()
      all[key] = input ~= "" and input or nil
      require("noethervim.util").write_state(args_file(), { next(all) and vim.json.encode(all) or "{}" })
      vim.notify(input ~= "" and ("%s now gets: %s"):format(name, input) or ("%s gets no arguments."):format(name))
    end)
  end)
end

-- ── What would run ───────────────────────────────────────────────────

--- A command of yours for this place: by project directory first, then by
--- filetype.
---@return string|fun(ctx: noethervim.RunContext)|nil command, string? cwd
local function yours(kind, ctx)
  local set = M.config()[kind] or {}
  local best, length = nil, 0
  for key, value in pairs(set) do
    if key:find("/", 1, true) then
      local dir = vim.fs.normalize(key):gsub("/$", "")
      if (ctx.path == dir or vim.startswith(ctx.path, dir .. "/")) and #dir > length then
        best, length = { value = value, dir = dir }, #dir
      end
    end
  end
  if best then return best.value, best.dir end
  return set[ctx.ft], kind == "project" and project.root(ctx.path, ctx.ft) or nil
end

--- The plan for a command of yours. In a string `{file}`, `{dir}` and
--- `{args}` stand for those; a file's command without `{file}` is given it at the end,
--- as an interpreter is.
local function your_plan(value, kind, ctx, root)
  if type(value) == "function" then value = value(ctx) end
  if type(value) ~= "string" then return type(value) == "table" and value or nil end
  local cmd = value
  if kind == "file" and not cmd:find("{file}", 1, true) then cmd = cmd .. " {file}" end
  local takes = kind == "file" and ctx.itself or "project"
  local args = ctx.given(takes)
  if args ~= "" and not cmd:find("{args}", 1, true) then cmd = cmd .. " {args}" end
  cmd = cmd:gsub("{(%a+)}", { file = esc(ctx.path), dir = esc(ctx.dir), args = args })
  return { cmd = cmd, cwd = root, takes = takes }
end

--- Why nothing can start, when the program a command begins with is not
--- there: a line in a terminal saying "command not found" does not say
--- where it comes from.
---@param cmd string
---@param lang? noethervim.Language
---@param cwd string
---@return string?
local function missing_tool(cmd, lang, cwd)
  -- `NAME=value program`
  local left = cmd
  while left:find("^[%a_][%w_]*=") do
    local rest = left:match("^[%w_]+='[^']*'%s+(.*)") or left:match('^[%w_]+="[^"]*"%s+(.*)') or left:match("^[%w_]+=[^%s'\"]*%s+(.*)")
    if not rest then return nil end
    left = rest
  end
  local bin = left:match("^'([^']+)'") or left:match("^([%w_./+-]+)%f[%s%z]")
  -- Anything else is the shell's to read: a variable, a `~`, a bracket.
  if not bin or vim.fn.executable(bin) == 1 then return nil end
  -- `./run.sh` is beside the project, and `source` is the shell's own.
  local ok, r = pcall(function()
    return vim.system({ "sh", "-c", 'command -v "$1"', "sh", bin }, { cwd = cwd }):wait(2000)
  end)
  if ok and r.code == 0 then return nil end
  if lang and lang.install and lang.install.exe == bin then
    return require("noethervim.language").absent(lang.install.text, lang.install.link)
  end
  return require("noethervim.language").absent("`" .. bin .. "`")
    .. (lang and lang.install and (". " .. lang.install.text .. ": " .. lang.install.link) or ".")
end

--- What a language is told about the buffer's file; nil and why when it has
--- none to run.
---@param buf? integer
---@return noethervim.RunContext? ctx, string? err
function M.context(buf)
  buf = number(buf)
  local ft, path = vim.bo[buf].filetype, vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= "" then return nil, "This window is not a file. Go to your code first." end
  if path == "" then return nil, "This buffer has no file yet. Save it with `:w name.ext`." end
  path = vim.fs.normalize(vim.uv.fs_realpath(path) or path)
  local text
  local itself = M.itself(path, ft)
  return { path = path, dir = vim.fs.dirname(path), ft = ft, itself = itself, args = M.args(path, ft, itself),
    given = function(program) return M.args(path, ft, program) end,
    text = function()
      text = text or table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
      return text
    end }
end

--- The plan of a command of yours, when lua/config.lua has one here.
---@param kind noethervim.RunKind
---@param ctx noethervim.RunContext
---@return noethervim.RunPlan?
function M.yours(kind, ctx)
  local value, root = yours(kind, ctx)
  return value and your_plan(value, kind, ctx, root) or nil
end

--- What running `kind` means for the buffer. `done` gets a plan with either
--- `cmd` and `cwd`, or `error`, or `choose`. It may be called at once.
---@param kind noethervim.RunKind
---@param buf? integer
---@param done fun(plan: noethervim.RunPlan)
---@param ours? boolean  what NoetherVim would run, whatever lua/config.lua says
function M.resolve(kind, buf, done, ours)
  local ctx, err = M.context(buf)
  if not ctx then return done({ error = err }) end
  local ft, path = ctx.ft, ctx.path

  local function finish(plan, checked)
    if plan.cmd then
      plan.cwd = plan.cwd or ctx.dir
      if not checked then
        plan.error = missing_tool(plan.cmd, require("noethervim.language").get(ft), plan.cwd)
        if plan.error then plan.cmd = nil end
      end
    end
    for _, item in ipairs(plan.choose and plan.choose.items or {}) do item.plan.cwd = item.plan.cwd or ctx.dir end
    done(plan)
  end

  local own = not ours and M.yours(kind, ctx)
  if own then return finish(own, true) end

  local lang = require("noethervim.language").get(ft)
  if lang and lang[kind] then return lang[kind](ctx, finish) end
  local bin = INTERPRETERS[ft]
  if bin and kind == "file" then
    return finish({ cmd = esc(project.tool(bin, ctx.dir)) .. " " .. esc(path) .. (ctx.args ~= "" and " " .. ctx.args or ""),
      takes = ctx.itself })
  end
  local name = ft ~= "" and ft or "this file"
  done({ error = kind == "project" and ("NoetherVim does not know how to run a %s project."):format(name)
    or ("NoetherVim does not know how to run %s."):format(name)
    .. " Set `run` in lua/config.lua (`:help noethervim-running`)." })
end

--- The command and its directory, waited for. nil and a reason when there
--- is none, or more than one. For scripts; a key uses `start()`.
---@param kind noethervim.RunKind
---@param buf? integer
---@return string? cmd, string? cwd, string? reason
function M.command(kind, buf)
  local plan
  M.resolve(kind, buf, function(p) plan = p end)
  vim.wait(120000, function() return plan ~= nil end, 20)
  if not plan then return nil, nil, "no answer" end
  if plan.choose then
    return nil, nil, plan.choose.prompt .. " "
      .. table.concat(vim.tbl_map(function(i) return i.label end, plan.choose.items), ", ")
  end
  if not plan.cmd then return nil, nil, plan.error end
  return plan.cmd, plan.cwd
end

--- Wait, inside a coroutine, for something that calls back: nvim-dap asks for
--- its configurations in one.
---@generic T
---@param start fun(done: fun(answer: T))
---@return T
function M.await(start)
  local co = assert(coroutine.running(), "await() outside a coroutine")
  local answer, answered, waiting
  start(function(a)
    answer, answered = a, true
    if waiting then
      waiting = false
      coroutine.resume(co)
    end
  end)
  if not answered then
    waiting = true
    coroutine.yield()
  end
  return answer
end

-- ── What went wrong ──────────────────────────────────────────────────

--- What a program printed, without what only a terminal reads: colors, and
--- the progress some report to it.
---@param line string
---@return string
function M.plain(line)
  return (line:gsub("\27%][^\7\27]*[\7\27]\\?", ""):gsub("\27%[[%d;?]*%a", ""):gsub("\27[^%[%]]", ""):gsub("\r", ""))
end

--- The places a failed run names, as quickfix items, and the one to go to.
---@param lines string[]  what it printed
---@param ft string
---@param cwd string
---@param root? string  places outside it are the libraries'
---@return table[] items, integer? first
function M.errors(lines, ft, cwd, root)
  local lang = require("noethervim.language").get(ft)
  if not (lang and lang.errors) then return {} end
  lines = vim.tbl_map(M.plain, lines)
  local back = vim.fn.chdir(cwd)
  local found = vim.fn.getqflist({ lines = lines, efm = lang.errors }).items or {}
  if back ~= "" then vim.fn.chdir(back) end
  root = vim.fs.normalize(vim.uv.fs_realpath(root or cwd) or root or cwd)
  -- A trace names places; what went wrong is a line of its own.
  local said = lang.error_says and ("\n" .. table.concat(lines, "\n") .. "\n"):match(lang.error_says) or ""
  local items, first = {}, nil
  for _, item in ipairs(found) do
    local name = item.valid == 1 and item.bufnr > 0 and vim.api.nvim_buf_get_name(item.bufnr) or ""
    local real = name ~= "" and vim.uv.fs_realpath(name)
    if real then
      if vim.trim(item.text or "") == "" then item.text = vim.trim(said) end
      items[#items + 1] = item
      local own = vim.fs.relpath(root, real)
      if own and not project.library("/" .. own) and (lang.error_last or not first) then
        first = #items
      end
    end
  end
  return items, first
end

--- Where a command of NoetherVim's own runs: the task runner when its bundle
--- is on, else core's float. Each sets it.
---@type fun(run: noethervim.Run)?
M.launch = nil

--- The same beside your code, for a server something else waits for. Only the
--- task runner can: core's float covers the code until the program ends.
---@type fun(run: noethervim.Run)?
M.serve = nil

--- The addresses the running programs have printed, by the directory each
--- runs in. A dev server takes another port when its own is in use.
---@type table<string, string>
M.served = {}

--- The address in a program's output: `http://localhost:5174`.
---@param lines string[]
---@return string?
function M.address_in(lines)
  for _, line in ipairs(lines) do
    -- Vite prints the port in bold.
    local plain = M.plain(line)
    local url = plain:match("https?://localhost:%d+") or plain:match("https?://127%.0%.0%.1:%d+")
    if url then return url end
  end
end

-- ── A key press ──────────────────────────────────────────────────────

--- Write the buffer, and the project's other changed files: what is
--- compiled or imported is what is on disk. `run = { save = false }` leaves
--- that to you.
---@param buf integer
---@return string? err
function M.save(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= "" or path == "" then return nil end
  if M.config().save == false then
    return not vim.uv.fs_stat(path) and "This file is not saved yet. Run `:w`." or nil
  end
  local bufs = { buf }
  local root = project.root(vim.fs.normalize(path), vim.bo[buf].filetype)
  for _, b in ipairs(root and vim.api.nvim_list_bufs() or {}) do
    if root and b ~= buf and vim.api.nvim_buf_is_loaded(b) and vim.bo[b].modified and vim.bo[b].buftype == ""
      and vim.fs.relpath(root, vim.fs.normalize(vim.api.nvim_buf_get_name(b))) then
      bufs[#bufs + 1] = b
    end
  end
  for _, b in ipairs(bufs) do
    local name = vim.api.nvim_buf_get_name(b)
    if vim.bo[b].modified or not vim.uv.fs_stat(name) then
      local ok, err = pcall(vim.api.nvim_buf_call, b, function() vim.cmd("silent update") end)
      if not ok or vim.bo[b].modified then
        local why = tostring(err or ""):match("E%d+:.*") or "it still has changes"
        return ("Not run: %s could not be saved (%s)."):format(vim.fn.fnamemodify(name, ":t"), why)
      end
    end
  end
end

--- The program picked in each project, until Neovim ends. Not kept longer: a
--- question once a session costs little, and an answer from last month that
--- nobody remembers giving costs a lot.
local picked = {} ---@type table<string, string>
local before = {} ---@type table<string, string>  what was picked until M.forget, offered first

---@param ctx noethervim.RunContext
local function pick_key(ctx) return project.top(ctx.path, ctx.ft) or ctx.path end

--- One of `choose.items`: the one picked before in this project, by running
--- or by debugging, or else the reader is asked.
---@param ctx noethervim.RunContext
---@param choose { prompt: string, own?: boolean, items: { label: string, plan: noethervim.RunPlan }[] }
---@param done fun(item: table?)
function M.pick(ctx, choose, done)
  local key = choose.own and ctx.path or pick_key(ctx)
  local items = vim.list_slice(choose.items)
  for i, item in ipairs(items) do
    if item.label == picked[key] then return done(item) end
    if item.label == before[key] then table.insert(items, 1, table.remove(items, i)) end
  end
  vim.ui.select(items, { prompt = choose.prompt, format_item = function(i) return i.label end }, function(item)
    if item then
      picked[key] = item.label
      if item.label ~= before[key] then
        vim.notify(require("noethervim.util").shown(("`%s` now runs %s. Press `<Leader>rw` to choose another."):format(
          choose.own and "<Leader>rf" or "<Leader>rp", item.label)))
      end
    end
    done(item)
  end)
end

--- Ask again which program, the next time it matters.
---@param ctx noethervim.RunContext
function M.forget(ctx)
  for _, key in ipairs({ pick_key(ctx), ctx.path }) do
    before[key], picked[key] = picked[key] or before[key], nil
  end
end

---@class noethervim.Run: noethervim.RunPlan
---@field cmd string
---@field cwd string
---@field name string  what to call it: `Run demo/main.py`
---@field kind noethervim.RunKind
---@field focus boolean
---@field ft string
---@field root? string  the project's directory

--- Run `kind` for the current buffer: save it, find the command, and give
--- it to `launch`. Whatever stops that is said in one message.
---@param kind noethervim.RunKind
---@param launch fun(run: noethervim.Run)
function M.start(kind, launch)
  local buf = vim.api.nvim_get_current_buf()
  local err = M.save(buf)
  if err then return vim.notify(require("noethervim.util").shown(err), vim.log.levels.ERROR) end
  local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
  local ft = vim.bo[buf].filetype

  local answered = false
  local function go(plan, label)
    if plan.error then return vim.notify(require("noethervim.util").shown(plan.error), vim.log.levels.WARN) end
    if plan.note then vim.notify(require("noethervim.util").shown(plan.note)) end
    local root = project.root(path, ft)
    local what = kind == "project" and "project " .. vim.fs.basename(root or plan.cwd)
      or vim.fs.basename(vim.fs.dirname(path)) .. "/" .. vim.fs.basename(path)
    launch(vim.tbl_extend("force", plan, { kind = kind, ft = ft, root = root,
      -- An answer that took a while can find you elsewhere, or typing: a
      -- window that takes the cursor then would take your keys.
      focus = M.focus(kind) and vim.api.nvim_get_current_buf() == buf and vim.fn.mode() == "n",
      name = "Run " .. what .. (label and " (" .. label .. ")" or "") }) --[[@as noethervim.Run]])
  end
  M.resolve(kind, buf, function(plan)
    answered = true
    if plan.choose then
      return M.pick(assert(M.context(buf)), plan.choose, function(item)
        if item then go(item.plan, item.label) end
      end)
    end
    go(plan)
  end)
  -- CMake says itself that it is configuring. The rest is quick, or silent.
  vim.defer_fn(function()
    if not answered and ft == "python" then vim.notify("Finding this project's Python environment ...") end
  end, 400)
end

--- The program of `plan`, from a coroutine: the reader is asked where there
--- are several. nil when nothing was picked.
---@param ctx noethervim.RunContext
---@param plan noethervim.RunPlan
---@return noethervim.RunPlan?
function M.chosen(ctx, plan)
  if not plan.choose then return plan end
  local picked = M.await(function(done) M.pick(ctx, plan.choose, done) end)
  return picked and picked.plan or nil
end

--- Choose again which program of the project runs, and run it.
---@param launch fun(run: noethervim.Run)
function M.which(launch)
  local buf = vim.api.nvim_get_current_buf()
  local ctx, err = M.context(buf)
  if not ctx then return vim.notify(require("noethervim.util").shown(err --[[@as string]]), vim.log.levels.WARN) end
  local function try(kinds)
    local kind = table.remove(kinds, 1)
    if not kind then
      return vim.notify("There is only one program to run here.")
    end
    M.resolve(kind, buf, function(plan)
      if not plan.choose then return try(kinds) end
      M.forget(ctx)
      M.start(kind, launch)
    end)
  end
  try({ "project", "file" })
end

return M
