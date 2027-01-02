--- The run keys: save, ask when there are several programs, and hand the
--- command over. What the command is, is decided in run/plan.lua; the
--- arguments are in run/arguments.lua, and what is made of the output in
--- run/output.lua.

local M = {}

local language = require("noethervim.language")
local plans, arguments = require("noethervim.run.plan"), require("noethervim.run.arguments")

---@param buf? integer
---@return integer
local function number(buf)
  if not buf or buf == 0 then return vim.api.nvim_get_current_buf() end
  return buf
end

---@alias noethervim.RunKind "file"|"project"

--- Whether a run of `kind` takes the cursor to its output, so that a program
--- asking for input gets it.
---@param kind noethervim.RunKind
---@return boolean
function M.focus(kind)
  local focus = plans.config().focus
  if type(focus) == "table" then focus = focus[kind] end
  return focus ~= false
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

-- Commands were put in `languages` here until 2026-12-31. An error in a file of
-- yours skips the rest of it, so this takes what is put in, and says so.
local told = false
local function moved()
  if told then return end
  told = true
  vim.notify("`require(\"noethervim.run\").languages` is gone.\nMove your commands to `lua/languages/<filetype>.lua`: "
    .. "`:help noethervim-own-language`.", vim.log.levels.WARN, { title = "NoetherVim" })
end
M.languages = setmetatable({}, { __newindex = moved, __index = function()
  moved()
  return setmetatable({}, { __newindex = function() end })
end })

-- ── A key press ──────────────────────────────────────────────────────

--- Write the buffer, and the project's other changed files: what is
--- compiled or imported is what is on disk. `run = { save = false }` leaves
--- that to you.
---@param buf integer
---@return string? err
function M.save(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= "" or path == "" then return nil end
  if plans.config().save == false then
    return not vim.uv.fs_stat(path) and "This file is not saved yet. Run `:w`." or nil
  end
  local bufs = { buf }
  local root = language.root(vim.fs.normalize(path), vim.bo[buf].filetype)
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
        local why = tostring(err or ""):match("E%d+:[^\n]*") or "it still has changes"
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
local function pick_key(ctx) return language.top(ctx.path, ctx.ft) or ctx.path end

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
    local root = language.root(path, ft)
    local what = kind == "project" and "project " .. vim.fs.basename(root or plan.cwd)
      or vim.fs.basename(vim.fs.dirname(path)) .. "/" .. vim.fs.basename(path)
    launch(vim.tbl_extend("force", plan, { kind = kind, ft = ft, root = root,
      -- An answer that took a while can find you elsewhere, or typing: a
      -- window that takes the cursor then would take your keys.
      focus = M.focus(kind) and vim.api.nvim_get_current_buf() == buf and vim.fn.mode() == "n",
      name = "Run " .. what .. (label and " (" .. label .. ")" or "") }) --[[@as noethervim.Run]])
  end
  plans.resolve(kind, buf, function(plan)
    answered = true
    if plan.choose then
      return M.pick(assert(plans.context(buf)), plan.choose, function(item)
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
  local picked = plans.await(function(done) M.pick(ctx, plan.choose, done) end)
  return picked and picked.plan or nil
end

--- Choose again which program of the project runs, and run it.
---@param launch fun(run: noethervim.Run)
function M.which(launch)
  local buf = vim.api.nvim_get_current_buf()
  local ctx, err = plans.context(buf)
  if not ctx then return vim.notify(require("noethervim.util").shown(err --[[@as string]]), vim.log.levels.WARN) end
  local function try(kinds)
    local kind = table.remove(kinds, 1)
    if not kind then
      return vim.notify("There is only one program to run here.")
    end
    plans.resolve(kind, buf, function(plan)
      if not plan.choose then return try(kinds) end
      M.forget(ctx)
      M.start(kind, launch)
    end)
  end
  try({ "project", "file" })
end

--- The command and its directory, waited for. nil and a reason when there
--- is none, or more than one. For scripts; a key uses `start()`.
---@param kind noethervim.RunKind
---@param buf? integer
---@return string? cmd, string? cwd, string? reason
function M.command(kind, buf)
  local plan
  plans.resolve(kind, buf, function(p) plan = p end)
  vim.wait(120000, function() return plan ~= nil end, 20)
  if not plan then return nil, nil, "no answer" end
  if plan.choose then
    return nil, nil, plan.choose.prompt .. " "
      .. table.concat(vim.tbl_map(function(i) return i.label end, plan.choose.items), ", ")
  end
  if not plan.cmd then return nil, nil, plan.error end
  return plan.cmd, plan.cwd
end

-- ── Arguments ────────────────────────────────────────────────────────

--- The program of the file or of its project. Where those are two, or one is
--- to be chosen, the reader is asked.
---@param ctx noethervim.RunContext
---@param buf integer
---@param done fun(program: string?)  nil when the project has one way to run, or none
local function program_of(ctx, buf, done)
  local function pick(choose) M.pick(ctx, choose, function(item) if item then done(item.plan.takes) end end) end
  plans.resolve("file", buf, function(own)
    if own.choose then return pick(own.choose) end
    plans.resolve("project", buf, function(whole)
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
  local ctx, err = plans.context(buf)
  if not ctx then return vim.notify(require("noethervim.util").shown(err --[[@as string]]), vim.log.levels.WARN) end
  program_of(ctx, buf, function(program)
    local name = arguments.name(ctx.path, ctx.ft, program)
    vim.ui.input({ prompt = ("Arguments for %s: "):format(name), default = arguments.of(ctx.path, ctx.ft, program) }, function(input)
      if not input then return end
      input = vim.trim(input)
      arguments.keep(input, ctx.path, ctx.ft, program)
      vim.notify(input ~= "" and ("%s now gets: %s"):format(name, input) or ("%s gets no arguments."):format(name))
    end)
  end)
end

return M
