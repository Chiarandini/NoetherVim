--- What <F5> offers in a JavaScript or TypeScript file.

local M = {}

M.SKIP = { "<node_internals>/**", "**/node_modules/**" }

---@param dap table
---@param base table
---@param fill fun(config: table, ctx: noethervim.RunContext): string|false|nil
local function entry(dap, base, fill)
  return require("noethervim.lib.shared.debug").entry(dap,
    vim.tbl_extend("keep", base, { type = "pwa-node", sourceMaps = true, skipFiles = M.SKIP }), fill)
end

--- A browser js-debug can drive: any that is Chromium underneath.
---@return string?
local function browser()
  for _, name in ipairs({ "google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "microsoft-edge",
    "brave-browser", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium", "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" }) do
    local exe = vim.fn.exepath(name)
    if exe ~= "" then return exe end
  end
end

--- The address a project's dev server answers at, by what it is made with.
---@param root string?
---@return string
local function address(root)
  local deps = M.deps(root)
  if deps.astro then return "http://localhost:4321" end
  if deps["@angular/core"] then return "http://localhost:4200" end
  if deps.vite or deps["@sveltejs/kit"] then return "http://localhost:5173" end
  return "http://localhost:3000"
end

---@param root string?
---@return table<string, string>
function M.deps(root)
  local pkg = root and require("noethervim.languages.javascript.node").package(root) or {}
  return vim.tbl_extend("keep", {}, pkg.dependencies or {}, pkg.devDependencies or {})
end

--- Whether something listens at `url`, on either of localhost's addresses.
---@param url string
---@param done fun(answers: boolean)
local function listening(url, done)
  local host, port = url:match("^%a+://([^:/]+):?(%d*)")
  if not host then return done(false) end
  port = tonumber(port) or url:find("^https") and 443 or 80
  local left, over = 0, false
  local function finish(yes)
    left = left - 1
    if over or not yes and left > 0 then return end
    over = true
    vim.schedule(function() done(yes) end)
  end
  local hosts = host == "localhost" and { "127.0.0.1", "::1" } or { host }
  for _, found in ipairs(host ~= "localhost" and vim.uv.getaddrinfo(host, nil, { socktype = "stream" }) or {}) do
    hosts[1] = found.addr
    break
  end
  left = #hosts
  for _, ip in ipairs(hosts) do
    local tcp = assert(vim.uv.new_tcp())
    local ok = pcall(tcp.connect, tcp, ip, port, function(err)
      tcp:close()
      finish(err == nil)
    end)
    if not ok then
      tcp:close()
      finish(false)
    end
  end
end

--- Start the project and wait for the address it prints.
---@param plan noethervim.RunPlan
---@param ctx noethervim.RunContext
---@param done fun(url: string?)
local function serve(plan, ctx, done)
  local run = require("noethervim.run")
  run.served[plan.cwd] = nil
  run.serve(vim.tbl_extend("force", plan, { kind = "project", ft = ctx.ft, root = plan.cwd, focus = false,
    name = "Run project " .. vim.fs.basename(plan.cwd) }) --[[@as noethervim.Run]])
  local tries = 0
  local function look()
    tries = tries + 1
    if run.served[plan.cwd] or tries > 100 then return done(run.served[plan.cwd]) end
    vim.defer_fn(look, 200)
  end
  look()
end

--- Open the page of a project, and start the project where it does not run.
---@param config table
---@param ctx noethervim.RunContext
---@param plan? noethervim.RunPlan  how the project starts, when that is known
---@return string|false|nil why
local function page(config, ctx, plan)
  local web, run = require("noethervim.languages.javascript.node"), require("noethervim.run")
  local plans = require("noethervim.run.plan")
  local exe = browser()
  if not exe then return "Debugging a page needs Chrome, Edge, Brave or Chromium, and none was found." end
  local root = plan and plan.cwd or web.root(ctx.path)
  local url = root and run.served[root] or address(root)
  -- Two projects share the default: another one of yours can be what answers.
  local other = vim.iter(run.served):any(function(cwd, at) return cwd ~= root and at == url end)
  if root and (other or not plans.await(function(done) listening(url, done) end)) then
    plan = run.chosen(ctx, plan or plans.await(function(done) plans.resolve("project", 0, done) end))
    if not plan then return false end
    if plan.error then return plan.error end
    if not run.serve then return ("Nothing answers at %s. Start the project first."):format(url) end
    local served = plans.await(function(done) serve(plan, ctx, done) end)
    if not served then return "The project printed no address to open. See the output below." end
    url, root = served, plan.cwd
  end
  url = vim.fn.input("Address: ", url)
  if url == "" then return "Nothing started: no address was given." end
  config.type, config.console = "pwa-chrome", nil
  config.runtimeExecutable, config.url, config.webRoot = exe, url, root or ctx.dir
end

--- The Node programs a debugger can join. Each answers at a port, 9229 unless
--- it was told another; the process says nothing js-debug would use.
---@param done fun(found: { port: integer, title: string }[])
function M.waiting(done)
  local ports = { [9229] = true }
  for _, process in ipairs(require("dap.utils").get_processes({ filter = "%-%-inspect" })) do
    local port = process.name:match("%-%-inspect[%w-]*=[%w.:%[%]]-(%d+)%f[%s%z]")
    if port then ports[tonumber(port)] = true end
  end
  local found, left = {}, vim.tbl_count(ports)
  for port in pairs(ports) do
    vim.system({ "curl", "-s", "--max-time", "2", ("http://127.0.0.1:%d/json/list"):format(port) }, { text = true }, vim.schedule_wrap(function(r)
      local ok, targets = pcall(vim.json.decode, r.stdout or "")
      for _, target in ipairs(ok and type(targets) == "table" and targets or {}) do
        if target.type == "node" then found[#found + 1] = { port = port, title = target.title } end
      end
      left = left - 1
      if left > 0 then return end
      table.sort(found, function(a, b) return a.port < b.port end)
      done(found)
    end))
  end
end

---@param dap table
---@param ft string
---@return table[]
function M.entries(dap, ft)
  local web = require("noethervim.languages.javascript.node")
  local list = {}
  -- JSX is compiled by the project: Node cannot start such a file.
  if not ft:find("react$") then
    list[#list + 1] = entry(dap, { name = "This file", own = true, console = "integratedTerminal" }, function(config, ctx)
      local node, why = web.runner(ctx)
      if not node then return why end
      config.runtimeExecutable, config.program, config.cwd = node, ctx.path, web.root(ctx.path) or ctx.dir
      config.args = require("noethervim.lib.shared.debug").args(ctx, ctx.itself, config.cwd)
    end)
  end
  list[#list + 1] = entry(dap, { name = "The project, by its start or dev script", console = "integratedTerminal" },
    function(config, ctx)
      local run, plans = require("noethervim.run"), require("noethervim.run.plan")
      local plan = run.chosen(ctx, plans.await(function(done) plans.resolve("project", 0, done) end))
      if not plan then return false end
      if plan.error then return plan.error end
      -- A command of yours: the debugger follows the Node programs it starts.
      if not plan.script then
        config.runtimeExecutable, config.runtimeArgs, config.cwd = "sh", { "-c", plan.cmd }, plan.cwd
        return
      end
      -- Vite only serves the files. The program is the page: a breakpoint in
      -- it is never reached in Vite itself.
      local pkg = require("noethervim.languages.javascript.node").package(plan.cwd) or {}
      if vim.trim((pkg.scripts or {})[plan.script] or ""):find("^vite%f[%s%z]") and not M.deps(plan.cwd)["@sveltejs/kit"]
        and not vim.trim(pkg.scripts[plan.script]):find("^vite%s+%a+") then
        return page(config, ctx, plan)
      end
      local pm = require("noethervim.languages.javascript.node").package_manager(plan.cwd)
      config.runtimeExecutable, config.runtimeArgs, config.cwd = pm, { "run", plan.script }, plan.cwd
      if plan.args ~= "" then
        if pm == "npm" then table.insert(config.runtimeArgs, "--") end
        config.args = require("noethervim.run.arguments").words(plan.args, plan.cwd)
      end
    end)
  list[#list + 1] = entry(dap, { name = "The page in a browser", type = "pwa-chrome" },
    function(config, ctx) return page(config, ctx) end)
  list[#list + 1] = entry(dap, { request = "attach", name = "A program already running (started with node --inspect)",
    -- What --inspect-brk holds back would stay so, with nothing to say it.
    continueOnAttach = true }, function(config, ctx)
      local plans = require("noethervim.run.plan")
      local found = plans.await(M.waiting)
      if #found == 0 then return "No program is waiting for the debugger. Start it with `node --inspect-brk file.js`." end
      local one = found[1]
      if #found > 1 then
        one = plans.await(function(done)
          vim.ui.select(found, { prompt = "Which program?", format_item = function(p) return ("%s (port %d)"):format(p.title, p.port) end }, done)
        end)
        if not one then return false end
      end
      config.joins = one.title
      config.port, config.cwd = one.port, web.root(ctx.path) or ctx.dir
    end)
  return list
end

--- Node reports the step off a module's last line as lines after the end of
--- the file, where there is nothing to show and nvim-dap gives an error.
---@param dap table
function M.keep_inside(dap)
  dap.listeners.before.stackTrace["noethervim_js_end"] = function(session, _, response)
    if not (session.config.type or ""):find("^pwa%-") then return end
    for _, frame in ipairs(response and response.stackFrames or {}) do
      local path = frame.source and (frame.source.sourceReference or 0) == 0 and frame.source.path
      local buf = path and vim.fn.bufnr(path) or -1
      if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
        local last = vim.api.nvim_buf_line_count(buf)
        if frame.line > last then frame.line, frame.column = last, 1 end
      end
    end
  end
end

return M
