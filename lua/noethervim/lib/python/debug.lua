--- Debugging Python under the project's interpreter, and the entries <F5>
--- offers. The entries are ours rather than nvim-dap-python's for two
--- reasons: a file is started the way <Leader>rf starts it, and the names
--- say what each does.

local M = {}

local shared = require("noethervim.lib.shared.debug")

--- The current file, started as <Leader>rf starts it.
---@param dap table
---@param name string
---@param ask? boolean  for arguments, this once
local function this_file(dap, name, ask)
  return shared.entry(dap, { type = "python", name = name, own = true, console = "integratedTerminal" }, function(config, ctx)
    local python = require("noethervim.language.python")
    ---@type { python: noethervim.Python, module?: string, cwd: string, error?: string }
    local how = python.launch(ctx)
    if how.error then return how.error end
    config.pythonPath, config.cwd = how.python.exe, how.cwd
    local script = python.script_of(ctx, how)
    if script or not how.module then
      config.program = script or ctx.path
    else
      config.module = how.module
    end
    if ask then
      config.args = require("noethervim.run.arguments").words(vim.fn.input("Arguments: "))
    else
      config.args = shared.args(ctx, script and vim.fs.basename(script) or ctx.itself, how.cwd)
    end
  end)
end

--- What <Leader>rp runs, for a breakpoint in a module that is not the program.
---@param dap table
local function the_project(dap)
  return shared.entry(dap, { type = "python", name = "The project", console = "integratedTerminal" }, function(config, ctx)
    local run, plans = require("noethervim.run"), require("noethervim.run.plan")
    local plan = run.chosen(ctx, plans.await(function(done) plans.resolve("project", 0, done) end))
    if not plan then return false end
    if not plan.debug then
      return plan.error or "The project's command is not one the Python debugger can start. \"This file\" debugs the file you are in."
    end
    config.program, config.module, config.cwd = plan.debug.program, plan.debug.module, plan.cwd
    config.pythonPath = require("noethervim.language.python").find(ctx.path).exe
    config.args = vim.list_extend(vim.list_slice(plan.debug.args or {}), shared.args(ctx, plan.takes, plan.cwd) or {})
  end)
end

function M.setup()
  local dap = require("dap")
  dap.configurations.python = vim.list_extend(dap.configurations.python or {}, {
    this_file(dap, "This file"),
    the_project(dap),
    this_file(dap, "This file, asking for arguments", true),
    { type = "python", request = "launch", name = "The examples in this file's docstrings (doctest)",
      module = "doctest", args = { "-v", "${file}" }, console = "integratedTerminal" },
    { type = "python", request = "attach", name = "A program already running under debugpy", joins = "the program",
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
        pythonPath = require("noethervim.language.python").find(vim.api.nvim_buf_get_name(0)).exe })
    end
    return config
  end
end

return M
