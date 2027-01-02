--- One answer to "what would run here?", for every key that asks: the float,
--- the task runner, a betterTerm terminal, the debugger, the card. The answer
--- is a plan. What goes into it is said by lua/config.lua for a project of
--- yours, and by the language for the rest.
---
--- An answer can take a moment (CMake configures, poetry is asked where its
--- environment is), so `resolve()` calls back.

local M = {}

local project = require("noethervim.project")
local arguments = require("noethervim.run.arguments")
local esc = vim.fn.shellescape

---@param buf? integer
---@return integer
local function number(buf)
  if not buf or buf == 0 then return vim.api.nvim_get_current_buf() end
  return buf
end

--- The `run` table of lua/config.lua.
---@return noethervim.RunConfig
function M.config() return require("noethervim.config").get().run or {} end

--- Where the program made from a single source file goes: the cache, one
--- directory for each source, never beside your file.
---@param path string
---@return string
function M.scratch(path)
  local dir = vim.fs.joinpath(vim.fn.stdpath("cache") --[[@as string]], "noethervim", "run", vim.fn.sha256(path):sub(1, 12))
  vim.fn.mkdir(dir, "p")
  return dir .. "/" .. vim.fn.fnamemodify(path, ":t:r")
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
  local dir, itself = vim.fs.dirname(path), arguments.itself(path, ft)
  return { path = path, dir = dir, ft = ft, itself = itself, args = arguments.of(path, ft, itself),
    root = require("noethervim.language").own_root(path, ft),
    given = function(program) return arguments.of(path, ft, program) end,
    tool = function(name) return project.tool(name, dir) end,
    await = M.await,
    text = function()
      text = text or table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
      return text
    end }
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
      local ok, err = coroutine.resume(co)
      if not ok then error(debug.traceback(co, tostring(err)), 0) end
    end
  end)
  if not answered then
    waiting = true
    coroutine.yield()
  end
  return answer
end

--- What a plan may hold, and of which type. The first two lines are what
--- everybody writes.
local PLAN = { cmd = { "string" }, build = { "string" }, program = { "string", "function" }, cwd = { "string" },
  note = { "string" }, error = { "string" }, choose = { "table" },
  takes = { "string", "boolean" }, debug = { "table" }, script = { "string" }, args = { "string" }, busy = { "string" },
  says = { "string" } }

--- What a language file or lua/config.lua says for a place, as a plan that
--- can run: placeholders filled in, paths made whole, arguments added. An
--- error says what is wrong in it.
---@param value noethervim.Command
---@param kind "file"|"project"|"tests"
---@param ctx noethervim.RunContext
---@param at? string  where it runs, when that is neither the project nor the file's directory
---@return noethervim.RunPlan?
function M.fill(value, kind, ctx, at)
  if type(value) == "function" then value = value(ctx) --[[@as string|noethervim.RunPlan]] end
  if value == nil then return nil end
  if type(value) ~= "string" and type(value) ~= "table" then error("it gave a " .. type(value) .. ", not a command or a table", 0) end
  local given = type(value) == "table" and value or { cmd = value } ---@type noethervim.RunPlan
  for key, set in pairs(given) do
    local kinds = PLAN[key]
    if not kinds then error(("there is no `%s`"):format(tostring(key)), 0) end
    if not vim.tbl_contains(kinds, type(set)) then error(("`%s` has to be a %s"):format(key, table.concat(kinds, " or a ")), 0) end
  end
  for _, key in ipairs({ "cmd", "build" }) do
    if given[key] and vim.trim(given[key]) == "" then error(type(value) == "table" and ("`%s` is empty"):format(key) or "it is empty", 0) end
  end
  local plan = vim.tbl_extend("force", {}, given) ---@type noethervim.RunPlan
  if given.error then return plan end
  if given.choose then
    plan.choose = vim.tbl_extend("force", given.choose, { items = vim.tbl_map(function(item)
      return { label = item.label, plan = M.fill(item.plan, kind, ctx, at) }
    end, given.choose.items) })
    return plan
  end
  if not (given.cmd or given.build) then error("a table needs `cmd` or `build`", 0) end

  local cwd = at or kind ~= "file" and ctx.root or ctx.dir
  if given.cwd then cwd = given.cwd:find("^[/~]") and vim.fs.normalize(given.cwd) or vim.fs.joinpath(cwd, given.cwd) end
  plan.cwd = cwd
  -- `takes` says that the command has its arguments already, or has none.
  local own = given.takes == nil and kind ~= "tests"
  plan.takes = given.takes or own and (kind == "file" and ctx.itself or "project") or nil
  local args = plan.takes and ctx.given(plan.takes) or ""

  local program = given.program
  if type(program) == "string" and program:sub(1, 1) ~= "/" then program = vim.fs.joinpath(cwd, program) end
  if given.build and not program and kind == "file" then program = M.scratch(ctx.path) end
  plan.program = program
  local path = type(program) == "string" and program or nil
  local function put(text)
    if own and not path and text:find("{program}", 1, true) then error("`{program}` needs `program`, or `build` in `file`", 0) end
    return (text:gsub("{(%a+)}", { file = esc(ctx.path), dir = esc(ctx.dir), args = args, program = path and esc(path) }))
  end
  local build = given.build and put(given.build) or nil
  plan.build = program and build or nil
  if given.cmd then
    plan.cmd = put(given.cmd .. (own and args ~= "" and not given.cmd:find("{args}", 1, true) and " {args}" or ""))
  else
    plan.cmd = path and build .. " && " .. esc(path) .. (args ~= "" and " " .. args or "") or build
  end
  if kind == "tests" and not given.says then
    plan.says = vim.trim(((given.cmd or given.build):gsub("{file}", vim.fs.basename(ctx.path)):gsub("{args}", "")))
  end
  return plan
end

--- The plan of a command of yours for this project, when lua/config.lua has
--- one. The directory named nearest to the file wins.
---@param kind noethervim.RunKind
---@param ctx noethervim.RunContext
---@return noethervim.RunPlan?
function M.yours(kind, ctx)
  local best, dir, length = nil, nil, 0
  for key, value in pairs(M.config()[kind] or {}) do
    local at = key:find("/", 1, true) and vim.fs.normalize(key):gsub("/$", "") or nil
    if at and (ctx.path == at or vim.startswith(ctx.path, at .. "/")) and #at > length then best, dir, length = value, at, #at end
  end
  if best == nil then return nil end
  local ok, plan = pcall(M.fill, best, kind, ctx, dir)
  if not ok then plan = { error = ("lua/config.lua, `run.%s`: %s"):format(kind, plan), wrong = true } end
  if plan then plan.from = "config" end
  return plan
end

--- The word a command begins with, where the shell would read one in quotes
--- as it stands. An apostrophe is written outside them: 'o'\''brien/run'.
---@param cmd string
---@return string?
local function quoted(cmd)
  local word, rest = cmd:match("^'([^']*)'(.*)")
  while word and rest:find("^\\''") do
    local more, after = rest:match("^\\''([^']*)'(.*)")
    if not more then return nil end
    word, rest = word .. "'" .. more, after
  end
  return word ~= "" and word or nil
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
  local bin = quoted(left) or left:match("^([%w_./+-]+)%f[%s%z]")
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

--- What running `kind` means for the buffer. `done` gets a plan with either
--- `cmd` and `cwd`, or `error`, or `choose`. It may be called at once.
---@param kind noethervim.RunKind
---@param buf? integer
---@param done fun(plan: noethervim.RunPlan)
---@param below? "config"|"yours"  what would run without the answer that came from there
function M.resolve(kind, buf, done, below)
  local ctx, err = M.context(buf)
  if not ctx then return done({ error = err }) end
  local lang = require("noethervim.language").get(ctx.ft)

  local own = not below and M.yours(kind, ctx)
  if own then return done(own) end

  if lang and lang[kind] then
    return lang[kind](ctx, function(plan)
      if plan.cmd then
        plan.error = missing_tool(plan.cmd, lang, plan.cwd --[[@as string]])
        if plan.error then plan.cmd = nil end
      end
      done(plan)
    end, below == "yours" and "ours" or nil)
  end
  local _, why = require("noethervim.language.load").get(ctx.ft)
  if why then return done({ error = ("lua/languages/%s.lua is not used: %s."):format(ctx.ft, why) }) end
  local name = ctx.ft ~= "" and ctx.ft or "this file"
  done({ error = kind == "project" and ("NoetherVim does not know how to run a %s project."):format(name)
    or ("NoetherVim does not know how to run %s. Describe it in lua/languages/ (`:help noethervim-own-language`)."):format(name) })
end

return M
