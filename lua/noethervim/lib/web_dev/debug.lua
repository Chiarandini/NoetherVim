--- What <F5> offers in a JavaScript or TypeScript file.

local M = {}

M.SKIP = { "<node_internals>/**", "**/node_modules/**" }

--- An entry worked out when it is picked. `fill` adds to the configuration,
--- or answers why it cannot.
---@param dap table
---@param base table
---@param fill fun(config: table, ctx: noethervim.RunContext): string?
local function entry(dap, base, fill)
  return setmetatable(vim.tbl_extend("keep", base, { type = "pwa-node", request = "launch" }), { __call = function(self)
    local config = {}
    for k, v in pairs(self) do config[k] = v end
    config.sourceMaps, config.skipFiles = true, M.SKIP
    local ctx, why = require("noethervim.run").context(0)
    if ctx then why = fill(config, ctx) end
    if why then
      vim.notify(why, vim.log.levels.WARN, { title = "Debugger" })
      config.program = dap.ABORT
    end
    return config
  end })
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
local function address(root)
  local project = require("noethervim.project")
  local pkg = root and project.package(root) or {}
  local deps = vim.tbl_extend("keep", {}, pkg.dependencies or {}, pkg.devDependencies or {})
  if deps.astro then return "http://localhost:4321" end
  if deps["@angular/core"] then return "http://localhost:4200" end
  if deps.vite or deps["@sveltejs/kit"] then return "http://localhost:5173" end
  return "http://localhost:3000"
end

---@param dap table
---@param ft string
---@return table[]
function M.entries(dap, ft)
  local web = require("noethervim.language.web")
  local list = {}
  -- JSX is compiled by the project: Node cannot start such a file.
  if not ft:find("react$") then
    list[#list + 1] = entry(dap, { name = "This file", console = "integratedTerminal" }, function(config, ctx)
      local node, why = web.runner(ctx)
      if not node then return why end
      config.runtimeExecutable, config.program, config.cwd = node, ctx.path, web.root(ctx.path) or ctx.dir
      if ctx.args ~= "" then config.args = require("noethervim.run").words(ctx.args, config.cwd) end
    end)
  end
  list[#list + 1] = entry(dap, { name = "The project, by its start or dev script", console = "integratedTerminal" },
    function(config, ctx)
      local run = require("noethervim.run")
      local plan = run.await(function(done) web.project(ctx, done) end)
      if plan.choose then
        local picked = run.await(function(done) run.pick(ctx, plan.choose, done) end)
        if not picked then return "Nothing was picked, so nothing was started." end
        plan = picked.plan
      end
      if plan.error then return plan.error end
      local pm = require("noethervim.project").package_manager(plan.cwd)
      config.runtimeExecutable, config.runtimeArgs, config.cwd = pm, { "run", plan.script }, plan.cwd
      if plan.args ~= "" then
        if pm == "npm" then table.insert(config.runtimeArgs, "--") end
        config.args = run.words(plan.args, plan.cwd)
      end
    end)
  list[#list + 1] = entry(dap, { name = "The page in a browser (the project has to be running)", type = "pwa-chrome" },
    function(config, ctx)
      local exe = browser()
      if not exe then return "This needs a browser made on Chromium (Chrome, Edge, Brave), and none was found." end
      local root = web.root(ctx.path)
      local url = vim.fn.input("Address: ", address(root))
      if url == "" then return "No address, so nothing was started." end
      config.runtimeExecutable, config.url, config.webRoot = exe, url, root or ctx.dir
    end)
  list[#list + 1] = { type = "pwa-node", request = "attach", name = "A program already running (started with node --inspect)",
    processId = require("dap.utils").pick_process, cwd = "${workspaceFolder}", sourceMaps = true, skipFiles = M.SKIP }
  return list
end

return M
