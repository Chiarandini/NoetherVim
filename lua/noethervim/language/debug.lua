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
local function show_errors(out, cwd)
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
    vim.fn.setqflist({}, " ", { title = "Build for debugging", items = items })
  else
    local back = vim.fn.chdir(cwd)
    vim.fn.setqflist({}, " ", { title = "Build for debugging", efm = vim.go.errorformat,
      lines = vim.split(vim.trim((out.stdout or "") .. "\n" .. (out.stderr or "")), "\n") })
    if back ~= "" then vim.fn.chdir(back) end
  end
  vim.cmd("botright copen | wincmd p")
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
    local plan = run.await(function(done) run.resolve("file", 0, done) end) ---@type noethervim.RunPlan
    if plan.choose then
      local picked = run.await(function(done) run.pick("debug" .. ctx.path, plan.choose, done) end)
      if not picked then return stop() end
      plan = picked.plan
    end
    if plan.error then return stop(plan.error) end
    if not plan.build then
      return stop("There is no program to debug for this file. In a test, <Leader>td debugs the one under the cursor.")
    end
    local why = check and check(ctx.path)
    if why then return stop(why) end

    vim.notify("Building ...", vim.log.levels.INFO, { title = "Debugger", id = "noethervim-debug-build" })
    local out = run.await(function(done)
      vim.system({ vim.o.shell, vim.o.shellcmdflag, plan.build }, { cwd = plan.cwd, text = true }, vim.schedule_wrap(done))
    end) ---@type vim.SystemCompleted
    if out.code ~= 0 then
      show_errors(out, plan.cwd --[[@as string]])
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
