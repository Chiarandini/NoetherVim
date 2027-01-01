--- Debugging Python under the project's interpreter, and the entries <F5>
--- offers. The entries are ours rather than nvim-dap-python's for two
--- reasons: a file is started the way <Leader>rf starts it, and the names
--- say what each does.

local M = {}

--- The configuration that runs the current file, worked out when it is
--- picked. nvim-dap calls it in a coroutine, so it may wait.
---@param extra table
local function this_file(extra)
  return setmetatable(vim.tbl_extend("error", { type = "python", request = "launch" }, extra), { __call = function(self)
    local dap = require("dap")
    local config = { type = self.type, request = self.request, name = self.name, console = "integratedTerminal",
      args = self.args }
    local ctx, err = require("noethervim.run").context(0)
    if not ctx then
      vim.notify(require("noethervim.util").shown(err --[[@as string]]), vim.log.levels.WARN)
      config.program = dap.ABORT
      return config
    end
    ---@type { python: noethervim.Python, module?: string, cwd: string, error?: string }
    local how = require("noethervim.run").await(function(done)
      require("noethervim.language.python").launch(ctx, done)
    end)
    config.pythonPath, config.cwd = how.python.exe, how.cwd
    local script = not how.error and require("noethervim.language.python").script_of(ctx, how) or nil
    if how.error then
      vim.notify(require("noethervim.util").shown(how.error), vim.log.levels.WARN)
      config.program = dap.ABORT
    elseif script then
      config.program = script
    elseif how.module then
      config.module = how.module
    else
      config.program = ctx.path
    end
    local given = ctx.given(script and vim.fs.basename(script) or ctx.itself)
    if config.args == nil and given ~= "" then config.args = require("noethervim.run").words(given, how.cwd) end
    return config
  end })
end

--- What <Leader>rp runs, for a breakpoint in a module that is not the program.
local function the_project()
  return setmetatable({ type = "python", request = "launch", name = "The project" }, { __call = function(self)
    local dap, run = require("dap"), require("noethervim.run")
    local config = { type = self.type, request = self.request, name = self.name, console = "integratedTerminal" }
    local function stop(why)
      if why then vim.notify(require("noethervim.util").shown(why), vim.log.levels.WARN, { title = "Debugger" }) end
      config.program = dap.ABORT
      return config
    end
    local ctx, err = run.context(0)
    if not ctx then return stop(err) end
    local plan = run.await(function(done) run.resolve("project", 0, done) end) ---@type noethervim.RunPlan
    if plan.choose then
      local picked = run.await(function(done) run.pick(ctx, plan.choose, done) end)
      if not picked then return stop() end
      plan = picked.plan
    end
    if not plan.debug then
      return stop(plan.error or "The project's command is not one the Python debugger can start. \"This file\" debugs the file you are in.")
    end
    config.program, config.module, config.cwd = plan.debug.program, plan.debug.module, plan.cwd
    config.pythonPath = require("noethervim.project").python(ctx.path).exe
    local given = ctx.given(plan.takes)
    config.args = vim.list_extend(vim.list_slice(plan.debug.args or {}), run.words(given, plan.cwd))
    return config
  end })
end

function M.setup()
  local dap = require("dap")
  dap.configurations.python = vim.list_extend(dap.configurations.python or {}, {
    this_file({ name = "This file" }),
    the_project(),
    this_file({ name = "This file, asking for arguments", args = function()
      return require("noethervim.run").words(vim.fn.input("Arguments: "))
    end }),
    { type = "python", request = "launch", name = "The examples in this file's docstrings (doctest)",
      module = "doctest", args = { "-v", "${file}" }, console = "integratedTerminal" },
    { type = "python", request = "attach", name = "A program already running under debugpy",
      connect = function()
        local host = vim.fn.input("Host: ", "127.0.0.1")
        return { host = host, port = tonumber(vim.fn.input("Port: ", "5678")) }
      end },
  })

  -- Every other configuration, a launch.json's included, that names no
  -- interpreter: nvim-dap-python would ask conda's variable first, which
  -- belongs to the shell and not to the project.
  dap.listeners.on_config["noethervim.python"] = function(config)
    if (config.type == "python" or config.type == "debugpy") and config.request == "launch"
      and not config.pythonPath and not config.python then
      config = vim.tbl_extend("force", config, {
        pythonPath = require("noethervim.project").python(vim.api.nvim_buf_get_name(0)).exe })
    end
    return config
  end
end

return M
