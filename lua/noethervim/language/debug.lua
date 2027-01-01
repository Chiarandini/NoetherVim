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
      local picked = run.await(function(done) run.pick("debug" .. ctx.path, plan.choose, done) end)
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

return M
