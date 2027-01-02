--- Debugging a compiled program: built first, every time, and the same one
--- <Leader>rf runs. A debugger started on last night's binary stops on the
--- wrong lines without a word.
---
--- For the bundles of compiled languages, which share the adapter too.

local M = {}

--- The errors of a build, in the quickfix list.
---@param out vim.SystemCompleted
---@param cwd string
---@param title? string
---@param ft? string  the language, for the way its compiler names a place
function M.show_errors(out, cwd, title, ft)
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
    local lang = ft and require("noethervim.language").get(ft)
    vim.fn.setqflist({}, " ", { title = title,
      efm = (lang and lang.errors and lang.errors .. "," or "") .. vim.go.errorformat,
      lines = vim.tbl_map(require("noethervim.run.output").plain,
        vim.split(vim.trim((out.stdout or "") .. "\n" .. (out.stderr or "")), "\n")) })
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

--- An nvim-dap configuration that is worked out when it is picked. nvim-dap
--- calls it in a coroutine, so `fill` may wait. It adds to the configuration;
--- what it returns stops the start: why, or false when the reader knows,
--- having picked nothing.
---
--- `base.own` marks an entry that means the file you are in: what was started
--- is then remembered for that file, and not for the project.
---@param dap table  the plugin, from the bundle that has it
---@param base table  `name`, `type` and what else the adapter takes
---@param fill fun(config: table, ctx: noethervim.RunContext): string|false|nil
---@return table
function M.entry(dap, base, fill)
  return setmetatable(vim.tbl_extend("keep", base, { request = "launch" }), { __call = function(self)
    local config = {}
    for k, v in pairs(self) do config[k] = v end
    config.own = nil
    local ctx, why = require("noethervim.run.plan").context(0) ---@type noethervim.RunContext?, string|false|nil
    if ctx then why = fill(config, ctx) end
    if why then vim.notify(require("noethervim.util").shown(why), vim.log.levels.WARN, { title = "Debugger" }) end
    if why ~= nil then config.program = dap.ABORT end
    return config
  end })
end

--- The arguments a program is given, as an adapter takes them: nil for none.
---@param ctx noethervim.RunContext
---@param program? string  a plan's `takes`
---@param cwd? string
---@return string[]?
function M.args(ctx, program, cwd)
  local given = ctx.given(program)
  return given ~= "" and require("noethervim.run.arguments").words(given, cwd) or nil
end

--- The plan a debugger can start, from a coroutine: what would run, or
--- where that is a command that does not say how, what would without it. Yours
--- in lua/config.lua is asked first, then your language file, then
--- NoetherVim's.
---@param ctx noethervim.RunContext
---@param kind noethervim.RunKind
---@param field "build"|"program"|"debug"  what such a plan has
---@return noethervim.RunPlan? plan, string|false|nil why  false when the reader picked nothing
function M.find(ctx, kind, field)
  local run, plans = require("noethervim.run"), require("noethervim.run.plan")
  local below, why ---@type "config"|"yours"|nil, string?
  repeat
    local answer = plans.await(function(done) plans.resolve(kind, 0, done, below) end)
    local plan = run.chosen(ctx, answer)
    if not plan then return nil, false end
    if plan[field] then return plan end
    why = why or plan.error
    -- A mistake in yours is not passed over.
    below = not plan.wrong and answer.from or nil
  until not below or below == "ours"
  return nil, why
end

--- What to debug for the current file, from a coroutine: the program
--- <Leader>rf runs, or for a file that is part of none, like a library's, the
--- project's.
---@param ctx noethervim.RunContext
---@param field "build"|"program"
---@return noethervim.RunPlan? plan, string|false|nil why
function M.plan(ctx, field)
  local first ---@type string?
  for _, kind in ipairs({ "file", "project" }) do
    local plan, why = M.find(ctx, kind, field)
    if plan or why == false then return plan, why end
    first = first or why
  end
  return nil, first or "Nothing to debug in this file. In a test, press `<Leader>td`."
end

--- The entry that builds the program of the current file, then starts it.
---@param dap table  the plugin, from the bundle that has it
---@param base table  `name`, `type` and what else the adapter takes
---@param check? fun(path: string): string?  why a program that builds cannot be debugged
---@return table
function M.program(dap, base, check)
  return M.entry(dap, base, function(config, ctx)
    local plan, none = M.plan(ctx, "build")
    if not plan then return none end
    local why = check and check(ctx.path)
    if why then return why end

    local built = require("noethervim.statusline.busy").start("building")
    local out = require("noethervim.run.plan").await(function(done)
      vim.system({ vim.o.shell, vim.o.shellcmdflag, plan.build }, { cwd = plan.cwd, text = true }, vim.schedule_wrap(done))
    end) ---@type vim.SystemCompleted
    built()
    if out.code ~= 0 then
      M.show_errors(out, plan.cwd --[[@as string]], nil, ctx.ft)
      return "Build failed. Press `]q` / `[q` to navigate errors."
    end
    local program, err = plan.program, nil
    if type(program) == "function" then
      program, err = program(out.stdout or "")
      if not program then return err or false end
    end
    config.program, config.cwd, config.args = program, plan.cwd, M.args(ctx, plan.takes, plan.cwd)
  end)
end

--- What was started, the latest first. An entry's `own` is remembered for the
--- file it was: in another one it would start another program. Anything else is the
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
  local ctx = require("noethervim.run.plan").context(buf)
  if not ctx then return dap.continue() end
  local root = require("noethervim.language").root(ctx.path, ctx.ft) or ctx.path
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
      local where = config.own and ctx.path or root
      -- Picked in this file, so it is what this file means from now on.
      started = vim.tbl_filter(function(s)
        return s.where ~= ctx.path and not (s.where == where and s.name == config.name)
      end, started)
      table.insert(started, 1, { name = config.name, where = where })
      if config ~= last then
        vim.notify(("`<F5>` now starts \"%s\". Press `%s` to choose another."):format(config.name,
          require("noethervim.util").shown("<Leader>dD")), vim.log.levels.INFO, { title = "Debugger" })
      end
      go(config)
    end)
  end)()
end

return M
