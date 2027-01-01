--- Debugging a compiled program: built first, every time, and the same one
--- <Leader>rf runs. A debugger started on last night's binary stops on the
--- wrong lines without a word.
---
--- For the bundles of compiled languages, which share the adapter too.

local M = {}

--- macOS with Developer Mode off: the system refuses debuggers, each of
--- which then fails in words of its own, or in none. nil when it is on.
---@return string?
function M.blocked()
  if vim.fn.has("mac") ~= 1 or M._allowed then return nil end
  local ok, r = pcall(function() return vim.system({ "DevToolsSecurity", "-status" }, { text = true }):wait(2000) end)
  if ok and (r.stdout or ""):find("disabled", 1, true) then
    return "macOS does not let debuggers attach to programs until Developer Mode is on. In a terminal: "
      .. "sudo DevToolsSecurity -enable (it asks for your password; `-disable` turns it off again)."
  end
  M._allowed = true
end

--- The errors of a build, in the quickfix list.
---@param out vim.SystemCompleted
---@param cwd string
---@param title? string
function M.show_errors(out, cwd, title)
  title = title or "Build for debugging"
  local items = {}
  -- Cargo's are JSON, a compiler message to a line.
  for line in (out.stdout or ""):gmatch("[^\n]+") do
    local ok, msg = pcall(vim.json.decode, line, { luanil = { object = true } })
    local m = ok and type(msg) == "table" and msg.reason == "compiler-message" and msg.message
    if m and m.spans and m.spans[1] then
      local span = m.spans[1]
      for _, s in ipairs(m.spans) do if s.is_primary then span = s end end
      items[#items + 1] = { filename = cwd .. "/" .. span.file_name, lnum = span.line_start, col = span.column_start,
        text = m.message, type = m.level == "error" and "E" or "W" }
    end
  end
  if #items > 0 then
    vim.fn.setqflist({}, " ", { title = title, items = items })
  else
    local back = vim.fn.chdir(cwd)
    vim.fn.setqflist({}, " ", { title = title, efm = vim.go.errorformat,
      lines = vim.split(vim.trim((out.stdout or "") .. "\n" .. (out.stderr or "")), "\n") })
    if back ~= "" then vim.fn.chdir(back) end
  end
  vim.cmd("botright copen | wincmd p")
end

--- Why the debugger of a language is not there, when it is not. Asking gets
--- the installation going where nothing has yet.
---@param name string  the language
---@param package string  Mason's name for it
---@param program? string  its executable, when that has another name
---@return string? why, boolean? soon  whether it is on its way
function M.absent(name, package, program)
  if vim.fn.executable(program or package) == 1 then return nil end
  local mason = require("noethervim.util.mason_install")
  local what = ("%s, the debugger for %s, is"):format(package, name)
  if vim.g.noethervim_auto_install == false then
    return ("%s not installed: `:MasonInstall %s` does it."):format(what, package), false
  end
  if not mason.installing(package) then mason.ensure({ package }) end
  if require("noethervim.util.notice").seen("install-failed:" .. package) then
    return ("%s not installed: the last try failed, and this one may too. `:MasonLog` says why."):format(what), false
  end
  return what .. " being installed. Try again in a moment; `:Mason` shows how far it is.", true
end

--- Register codelldb, which debugs every compiled language here. Two bundles
--- call this, and rustaceanvim registers its own where there is none.
---
--- Mason puts its bin directory first on PATH, so the name is enough.
---@param dap table  the plugin, from the bundle that has it
function M.codelldb(dap)
  if dap.adapters.codelldb ~= nil then return end
  dap.adapters.codelldb = {
    type = "server",
    -- The first start after an install or an update is slow on macOS.
    options = { initialize_timeout_sec = 20 },
    port = "${port}",
    executable = { command = "codelldb", args = { "--port", "${port}" } },
  }
  if vim.fn.has("win32") == 1 then return end
  -- codelldb starts the program through a helper in the terminal. The helper
  -- waits for an answer codelldb does not send when the program ends, and
  -- prints "EOF while parsing a value" under the output of a good run. What
  -- really fails to start, codelldb reports itself.
  dap.listeners.after.initialize["noethervim_codelldb"] = function(session)
    if session.config.type ~= "codelldb" then return end
    local requests = session.handlers.reverse_requests
    local run = requests.runInTerminal
    requests.runInTerminal = function(self, request)
      request.arguments.args = vim.list_extend({ "sh", "-c", '"$@" 2>/dev/null || true', "codelldb" },
        request.arguments.args)
      return run(self, request)
    end
  end
end

--- What to debug for the current file, from a coroutine: the program
--- <Leader>rf runs, or for a file that is part of none, like a library's, the
--- project's. `field` is what such a plan has, `build` or `program`.
---@param ctx noethervim.RunContext
---@param field "build"|"program"
---@return noethervim.RunPlan? plan, string? why  neither when the reader picked nothing
function M.plan(ctx, field)
  local run = require("noethervim.run")
  local first ---@type string?
  for _, kind in ipairs({ "file", "project" }) do
    local plan = run.await(function(done) run.resolve(kind, 0, done) end) ---@type noethervim.RunPlan
    if plan.choose then
      local picked = run.await(function(done) run.pick(ctx, plan.choose, done) end)
      if not picked then return nil end
      plan = picked.plan
    end
    if plan[field] then return plan end
    first = first or plan.error
  end
  return nil, first or "There is no program to debug for this file. In a test, <Leader>td debugs the one under the cursor."
end

--- An nvim-dap configuration for the program of the current file. nvim-dap
--- calls it, in a coroutine, when it is picked.
---@param dap table  the plugin, from the bundle that has it
---@param config table  `name`, `type` and what else the adapter takes
---@param check? fun(path: string): string?  why a program that builds cannot be debugged
---@return table
function M.program(dap, config, check)
  return setmetatable(vim.tbl_extend("keep", config, { request = "launch" }), { __call = function(self)
    local run = require("noethervim.run")
    local result = {}
    for k, v in pairs(self) do result[k] = v end

    local function stop(why)
      if why then vim.notify(why, vim.log.levels.WARN, { title = "Debugger" }) end
      result.program = dap.ABORT
      return result
    end

    local ctx, err = run.context(0)
    if not ctx then return stop(err) end
    local plan, none = M.plan(ctx, "build")
    if not plan then return stop(none) end
    local why = check and check(ctx.path)
    if why then return stop(why) end

    vim.notify("Building ...", vim.log.levels.INFO, { title = "Debugger", id = "noethervim-debug-build" })
    local out = run.await(function(done)
      vim.system({ vim.o.shell, vim.o.shellcmdflag, plan.build }, { cwd = plan.cwd, text = true }, vim.schedule_wrap(done))
    end) ---@type vim.SystemCompleted
    if out.code ~= 0 then
      M.show_errors(out, plan.cwd --[[@as string]])
      return stop("Not started: the build failed. Its errors are in the list below; ]q goes to the next.")
    end
    local program = plan.program
    if type(program) == "function" then
      program, err = program(out.stdout or "")
      if not program then return stop(err) end
    end
    result.program, result.cwd = program, plan.cwd
    if ctx.args ~= "" then result.args = run.words(ctx.args, plan.cwd) end
    return result
  end })
end

--- What was started, the latest first. "This file" is remembered for the file
--- it was: in another one it would start another program. Anything else is the
--- whole project's.
local started = {} ---@type { name: string, where: string }[]

--- The entry to start without asking: the latest started from here that is
--- still on offer, this file's own before the project's.
---@param configs table[]
---@param file string
---@param root string
---@return table?
local function remembered(configs, file, root)
  for _, where in ipairs({ file, root }) do
    for _, before in ipairs(started) do
      for _, config in ipairs(before.where == where and configs or {}) do
        if config.name == before.name then return config end
      end
    end
  end
end

--- Start debugging: what was started here before, or else the reader is
--- asked. For the time Neovim runs, like the program <Leader>rf runs.
---@param dap table  the plugin, from the bundle that has it
---@param again? boolean  ask, whatever was started before
function M.start(dap, again)
  local buf = vim.api.nvim_get_current_buf()
  local ctx = require("noethervim.run").context(buf)
  if not ctx then return dap.continue() end
  local root = require("noethervim.project").root(ctx.path, ctx.ft) or ctx.path
  coroutine.wrap(function()
    local configs = {}
    local sources = vim.tbl_keys(dap.providers.configs)
    table.sort(sources)
    for _, source in ipairs(sources) do vim.list_extend(configs, dap.providers.configs[source](buf) or {}) end
    -- nvim-dap says what there is to say about having none.
    if #configs == 0 then return dap.continue() end
    local function go(config) dap.run(config, { filetype = ctx.ft }) end
    if again then require("noethervim.run").forget(ctx) end
    if #configs == 1 then return go(configs[1]) end
    local last = remembered(configs, ctx.path, root)
    if last and not again then return go(last) end

    vim.ui.select(configs, { prompt = "Debug what?", format_item = function(c) return c.name end }, function(config)
      if not config then return end
      local own = config.name:lower():find("this file", 1, true) ~= nil
      local where = own and ctx.path or root
      -- Picked in this file, so it is what this file means from now on.
      started = vim.tbl_filter(function(s)
        return s.where ~= ctx.path and not (s.where == where and s.name == config.name)
      end, started)
      table.insert(started, 1, { name = config.name, where = where })
      if config ~= last then
        vim.notify(("`<F5>` starts \"%s\" %s until you quit. `%s` asks again."):format(config.name,
          own and "in this file" or "in this project", require("noethervim.util").shown("<Leader>dD")), vim.log.levels.INFO, { title = "Debugger" })
      end
      go(config)
    end)
  end)()
end

return M
