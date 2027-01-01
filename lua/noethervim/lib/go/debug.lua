--- The entries <F5> offers in a Go file: nvim-dap-go's, fewer and by name.
---
--- Its seven include three ways to run one file, which fails for a program
--- of two files, and "Debug Package", which is what was wanted.

local M = {}

--- Run delve in the Console panel. On its own it has no terminal, and a
--- program that asks for input would read the end of a file at once.
---@param dap table
---@param stock function  nvim-dap-go's adapter
local function in_console(dap, stock)
  return function(callback, config)
    if config.console ~= "integratedTerminal" then return stock(callback, config) end
    local socket = assert(vim.uv.new_tcp())
    socket:bind("127.0.0.1", 0)
    local port = socket:getsockname().port
    socket:close()
    local open = dap.defaults.go.terminal_win_cmd
    local buf, win ---@type integer, integer?
    if type(open) == "function" then
      buf, win = open(config)
    else
      local code = vim.api.nvim_get_current_win()
      vim.cmd(open)
      buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_set_current_win(code)
    end
    vim.bo[buf].modified = false
    vim.api.nvim_buf_call(buf, function()
      vim.fn.jobstart({ "dlv", "dap", "-l", "127.0.0.1:" .. port }, { term = true, cwd = config.cwd,
        height = win and vim.api.nvim_win_get_height(win), width = win and vim.api.nvim_win_get_width(win) })
    end)
    callback({ type = "server", host = "127.0.0.1", port = port, options = { max_retries = 60, initialize_timeout_sec = 60 } })
  end
end

--- The program of the current file's package, as <Leader>rf runs it.
---@param dap table
local function program(dap)
  return setmetatable({ type = "go", request = "launch", name = "This program" }, { __call = function(self)
    local run = require("noethervim.run")
    local config = { type = self.type, request = self.request, name = self.name, console = "integratedTerminal" }
    local ctx, err = run.context(0)
    local function stop(why)
      vim.notify(why, vim.log.levels.WARN, { title = "Debugger" })
      config.program = dap.ABORT
      return config
    end
    if not ctx then return stop(err) end
    local plan = run.await(function(done) run.resolve("file", 0, done) end) ---@type noethervim.RunPlan
    if plan.error then return stop(plan.error) end
    if not plan.program then
      return stop("This file's package is a library, or its tests: there is no program to start. In a test, "
        .. "<Leader>td debugs the one under the cursor.")
    end
    config.program, config.cwd = plan.program, plan.cwd
    if ctx.args ~= "" then config.args = run.words(ctx.args, plan.cwd) end
    return config
  end })
end

function M.setup()
  local dap = require("dap")
  -- Yours, from nvim-dap-go's `dap_configurations`, come after its own
  -- seven and stay.
  local stock = { ["Debug"] = true, ["Debug (Arguments)"] = true, ["Debug (Arguments & Build Flags)"] = true,
    ["Debug Package"] = true, ["Attach"] = true, ["Debug test"] = true, ["Debug test (go.mod)"] = true }
  local names = { ["Debug test (go.mod)"] = "All tests of this package", ["Attach"] = "A program already running" }
  local kept = {}
  for _, config in ipairs(dap.configurations.go or {}) do
    if names[config.name] then
      kept[#kept + 1] = vim.tbl_extend("force", config, { name = names[config.name],
        program = config.mode == "test" and "${fileDirname}" or config.program })
    elseif not stock[config.name] then
      kept[#kept + 1] = config
    end
  end
  table.insert(kept, 1, program(dap))
  dap.adapters.go = in_console(dap, dap.adapters.go)
  dap.configurations.go = kept
end

return M
