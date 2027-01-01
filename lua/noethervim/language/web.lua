--- JavaScript and TypeScript: Node for a file, package.json for a project.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.web: noethervim.Language
local M = { name = "JavaScript/TypeScript",
  fts = { "javascript", "typescript", "javascriptreact", "typescriptreact", "html" } }

M.errors = [[%f(%l\,%c): error %m,%*\sat %.%#(file://%f:%l:%c),%*\sat file://%f:%l:%c,%*\sat %.%#(%f:%l:%c),%*\sat %f:%l:%c,file://%f:%l,%f:%l]]

--- npm makes a CommonJS project unless told, where every `import` is an error.
local INIT = "npm init -y && npm pkg set type=module"

M.error_says = "\n%s*(%a*Error[^\n]*: [^\n]+)"

M.install = { text = "Node", exe = "node", link = "https://nodejs.org/en/download" }

function M.root(path) return (project.up(path, { "package.json" })) end

--- Where Vitest starts for a test: beside the configuration that covers it,
--- whose paths begin there, or in the package.
---@param path string
---@return string?
function M.vitest_dir(path)
  local names = {}
  for _, name in ipairs({ "vitest", "vite" }) do
    for _, ext in ipairs({ "ts", "js", "mts", "mjs" }) do names[#names + 1] = ("%s.config.%s"):format(name, ext) end
  end
  return project.up(path, names) or M.root(path)
end

--- The workspace above the package at `root`, and its packages.
---@param root string
---@return string? top, string[] patterns
local function workspace(root)
  local dir = root ---@type string?
  while dir do
    local yaml, pkg = project.read(dir .. "/pnpm-workspace.yaml"), project.package(dir)
    local patterns = pkg and pkg.workspaces
    if type(patterns) == "table" then patterns = patterns.packages or patterns end
    if yaml then
      patterns = {}
      for name in ((yaml .. "\n"):match("packages:%s*\n(.*)") or ""):gmatch("[^\n]+") do
        local pattern = name:match("^%s*%-%s*[\"']?([^\"'#%s]+)")
        if not pattern then break end
        patterns[#patterns + 1] = pattern
      end
    end
    if type(patterns) == "table" and #patterns > 0 then return dir, patterns end
    if project.exists(dir, ".git") then return nil, {} end
    local above = project.up(vim.fs.dirname(dir), { "package.json", "pnpm-workspace.yaml" })
    dir = above ~= dir and above or nil
  end
  return nil, {}
end

function M.top(path)
  local root = M.root(path)
  return root and (workspace(root)) or root
end

--- The workspace around the package at `root`, and then its packages; none
--- outside a workspace.
---@param root string
---@return string[] dirs
function M.packages(root)
  local top, patterns = workspace(root)
  local dirs = { top }
  for _, pattern in ipairs(top and patterns or {}) do
    if top and pattern:sub(1, 1) ~= "!" then
      for _, file in ipairs(vim.fn.glob(vim.fn.escape(top, "[]*?") .. "/" .. pattern .. "/package.json", true, true)) do
        dirs[#dirs + 1] = vim.fs.dirname(vim.fs.normalize(file))
      end
    end
  end
  return dirs
end

--- The script that starts the package at `root`.
---@param root string
---@return string?
local function starts(root)
  local scripts = (project.package(root) or {}).scripts
  if type(scripts) ~= "table" then return nil end
  return scripts.start and "start" or scripts.dev and "dev" or nil
end

local function args(ctx) return ctx.args ~= "" and " " .. ctx.args or "" end

--- The version of this Node when it cannot run TypeScript as it is, which
--- 22.18 can, and 23.6 and later. Asked each time: updating Node is what the
--- message says to do.
---@param node string
---@return string? version
local function too_old(node)
  local ok, r = pcall(function() return vim.system({ node, "--version" }, { text = true }):wait(3000) end)
  local v = ok and vim.version.parse(vim.trim(r.stdout or ""))
  -- Not to be asked is not a reason to refuse.
  if not v or vim.version.ge(v, { 23, 6, 0 }) or (v.major == 22 and v.minor >= 18) then return nil end
  return tostring(v)
end

--- What to say when the packages have not been installed, or nil.
---@param root string
---@return string?
function M.not_installed(root)
  local pkg = project.package(root) or {}
  if not next(pkg.dependencies or {}) and not next(pkg.devDependencies or {}) then return nil end
  if project.up(root, { "node_modules", ".pnp.cjs" }) then return nil end
  return ("This project's packages are not installed. In %s, run `%s install`.")
    :format(vim.fn.fnamemodify(root, ":~"), project.package_manager(root))
end

--- Whether a file holds tests, by the names Vitest and Jest look for.
---@param path string
---@return boolean
function M.is_test_file(path)
  return path:find("%.[cm]?[jt]sx?$") ~= nil
    and (path:find("/__tests__/", 1, true) or path:find("%.test%.%w+$") or path:find("%.spec%.%w+$")) ~= nil
end

--- What runs the tests of the package around `path`: the one it names, or
--- for a package that names neither, the one it finds installed. With both,
--- the one its `test` script starts.
---@param path string
---@return "vitest"|"jest"|nil runner, string? exe
function M.test_runner(path)
  local root = M.root(path)
  if not root then return nil end
  local pkg = project.package(root) or {}
  local script = vim.tbl_get(pkg, "scripts", "test")
  script = type(script) == "string" and script or ""
  local function one(has)
    local vitest, jest = has("vitest"), has("jest")
    return vitest and jest and script:find("jest", 1, true) and "jest" or vitest and "vitest" or jest and "jest" or nil
  end
  local runner = one(function(name) return ((pkg.devDependencies or {})[name] or (pkg.dependencies or {})[name]) ~= nil end)
  -- npm puts what the other packages of a workspace use within reach too.
  if not runner and not script:find("node --test", 1, true) then
    runner = one(function(name) return project.node_bin(path, name) ~= nil end)
  end
  return runner, runner and project.node_bin(path, runner)
end

--- What runs a JavaScript or TypeScript file by itself.
---@param ctx noethervim.RunContext
---@return string? exe, string? error
function M.runner(ctx)
  local typescript = ctx.ft == "typescript"
  local tsx = typescript and project.node_bin(ctx.path, "tsx")
  if tsx then return tsx end
  local node = project.tool("node", ctx.dir)
  local old = typescript and too_old(node)
  if old then
    return nil, ("Node %s is too old to run TypeScript. Update Node, or add tsx: `npm install --save-dev tsx`")
      :format(old)
  end
  return node
end

--- A page: the project's server shows it where there is one, and a browser
--- opens the file itself where there is none.
local function page(ctx, done)
  local root = M.root(ctx.path)
  if root and next((project.package(root) or {}).scripts or {}) then return M.project(ctx, done) end
  for _, opener in ipairs({ "open", "wslview", "xdg-open" }) do
    if vim.fn.executable(opener) == 1 then return done({ cmd = opener .. " " .. esc(ctx.path) }) end
  end
  done({ error = "Opening a page needs `xdg-open`, which is not installed." })
end

function M.file(ctx, done)
  if ctx.ft == "html" then return page(ctx, done) end
  local root = M.root(ctx.path)
  if ctx.ft:find("react$") then
    if root then return M.project(ctx, done) end
    return done({ error = "JSX needs a project to compile it, and there is no package.json here." })
  end
  local runner, test = M.test_runner(ctx.path)
  if test and M.is_test_file(ctx.path) then
    if runner == "jest" then return done({ cmd = esc(test) .. " " .. esc(ctx.path), cwd = root }) end
    return done({ cmd = esc(test) .. " run " .. esc(ctx.path), cwd = M.vitest_dir(ctx.path) })
  end
  local typescript = ctx.ft == "typescript"
  if root and project.package_manager(root) == "bun" and vim.fn.executable("bun") == 1
    and not (typescript and project.node_bin(ctx.path, "tsx")) then
    return done({ cmd = "bun " .. esc(ctx.path) .. args(ctx), cwd = root, takes = ctx.itself })
  end
  local exe, why = M.runner(ctx)
  if not exe then return done({ error = why }) end
  local text = "\n" .. ctx.text()
  local compiled = typescript and not exe:find("tsx$") and (text:find("\n%s*enum%s+%w") or text:find("\n%s*export%s+enum%s")
    or text:find("\n%s*const%s+enum%s") or text:find("\n%s*export%s+const%s+enum%s"))
  done({ cmd = esc(exe) .. " " .. esc(ctx.path) .. args(ctx), cwd = root, takes = ctx.itself,
    -- Said and not in the way: a file may need none of them.
    note = root and M.not_installed(root) or compiled and "Node cannot run TypeScript's `enum`. To run this file, add tsx: "
      .. "`npm install --save-dev tsx`" or nil })
end

--- Test runners that are not Vitest or Jest. Their adapter is yours to add,
--- so nothing is said about a project that has one.
local OTHERS = { "@playwright/test", "mocha", "ava", "jasmine", "cypress" }

--- Whether a neotest adapter of yours runs these tests.
---@param name string
local function adapted(name)
  local lazy = package.loaded["lazy.core.config"]
  for plugin in pairs(lazy and lazy.plugins or {}) do
    if plugin:find("^neotest%-") and plugin:find(name, 1, true) then return true end
  end
  return false
end

--- A project whose tests neither Vitest nor Jest runs: Node's own runner,
--- Mocha, Playwright. Its `test` script does.
---@param ctx noethervim.RunContext
---@return noethervim.RunPlan?
local function tests_command(ctx)
  local root = M.root(ctx.path)
  if not root or ctx.ft == "html" or M.not_installed(root) or M.test_runner(ctx.path) then return nil end
  local pm = project.package_manager(root)
  for _, name in ipairs(OTHERS) do
    if project.up(root, { "node_modules/" .. name }) and adapted((name:gsub("^@", ""):gsub("/.*", ""))) then return nil end
  end
  if adapted("neotest-node") or pm == "bun" and adapted("bun") then return nil end
  for _, dir in ipairs({ root, M.top(ctx.path) }) do
    local script = vim.tbl_get(project.package(dir) or {}, "scripts", "test")
    -- `npm init` writes one that only fails.
    if type(script) == "string" and not script:find("no test specified", 1, true) then
      local says = pm == "bun" and "bun run test" or pm .. " test"
      return { cmd = says, cwd = dir, says = says }
    end
  end
  local text = ctx.text()
  local own = pm == "bun" and "bun test" or text:find("node:test", 1, true) and "node --test" or nil
  return own and { cmd = own, cwd = root, says = own } or nil
end

function M.tests(ctx, done) done(tests_command(ctx)) end

function M.ready(kind, ctx)
  if ctx.ft == "html" then
    return kind == "test" and "A page has no tests of its own: run them from a test file."
      or "A page is debugged from the script it loads: <F5> there offers \"The page in a browser\"."
  end
  if vim.fn.executable("node") ~= 1 then return "Node is not installed, or not on your PATH: " .. M.install.link end
  if kind == "debug" then
    local absent, soon = require("noethervim.language.debugger").absent(M.name, "js-debug-adapter")
    return absent, nil, soon
  end
  local root = M.root(ctx.path)
  if not root then return "JavaScript tests need a project, and there is no package.json here.", INIT end
  local missing = M.not_installed(root)
  if missing then return missing, project.package_manager(root) .. " install" end
  if M.test_runner(ctx.path) or tests_command(ctx) then return nil end
  for _, name in ipairs(OTHERS) do
    if project.up(root, { "node_modules/" .. name }) then return nil end
  end
  local pm = project.package_manager(root)
  local add = ("%s %s vitest"):format(pm, pm == "npm" and "install --save-dev" or "add --dev")
  return "This project has no test runner. To add Vitest: `" .. add .. "`", add
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No JavaScript project here (looked for package.json)." }) end
  local pkg = project.package(root)
  if not pkg then return done({ error = "package.json could not be read as JSON: " .. root .. "/package.json" }) end
  local missing = M.not_installed(root)
  if missing then return done({ error = missing }) end
  local pm = project.package_manager(root)
  local function plan(name, dir)
    local rel = vim.fs.relpath(M.top(ctx.path) or root, dir or root) or "."
    local takes = (rel == "." and "" or rel .. " ") .. name
    local given = ctx.given(takes)
    -- npm keeps what follows a script's name for itself unless told.
    return { cmd = pm .. " run " .. esc(name) .. (given ~= "" and (pm == "npm" and " -- " or " ") .. given or ""),
      cwd = dir or root, script = name, args = given, takes = takes }
  end
  local scripts = type(pkg.scripts) == "table" and pkg.scripts or {}
  if starts(root) then return done(plan(starts(root))) end
  -- A library of a workspace: what the whole, or the others, can start.
  local items = {}
  for _, dir in ipairs(M.packages(root)) do
    local name = starts(dir)
    if name then
      items[#items + 1] = { label = ("%s: %s"):format(project.package(dir).name or vim.fs.basename(dir), name), plan = plan(name, dir) }
    end
  end
  if #items == 1 then return done(items[1].plan) end
  if #items > 1 then return done({ choose = { prompt = "Start which package?", items = items } }) end
  local names = vim.tbl_keys(scripts)
  table.sort(names)
  if #names == 0 then return done({ error = "Nothing to run: package.json has no scripts." }) end
  done({ choose = { prompt = "Run which script?",
    items = vim.tbl_map(function(name) return { label = name, plan = plan(name) } end, names) } })
end

function M.toolchain(path)
  -- The Node that runs the file: a version manager may pick another than PATH.
  local exe = path and project.tool("node", vim.fs.dirname(path)) or "node"
  local node = require("noethervim.language").version({ exe, "--version" })
  if not node then
    return { id = "toolchain", state = "missing", text = "Node is not installed, or not on your PATH", absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = "Node " .. node:gsub("^v", "") }
end

function M.place(path)
  local root = M.root(path)
  if not root then
    return { id = "project", state = "note", outside = true, text = "no package.json: this file runs by itself, without packages",
      cmd = INIT, cwd = vim.fs.dirname(path) }
  end
  local pkg, pm = project.package(root), project.package_manager(root)
  if not pkg then return { id = "project", state = "missing", text = "package.json could not be read as JSON", cwd = root } end
  if M.not_installed(root) then
    return { id = "project", state = "missing", text = "its packages are not installed yet", cmd = pm .. " install", cwd = root }
  end
  local function name(dir)
    local its = (project.package(dir) or {}).name
    return type(its) == "string" and its or vim.fs.basename(dir)
  end
  local top = workspace(root)
  return { id = "project", state = "ok", cwd = root,
    text = ("%s (%s)"):format(project.described(name(root), top and top ~= root and name(top) or nil), pm) }
end

M.repl = { javascript = "Node" }

function M.test_file(ctx)
  local stem, ext = ctx.path:match("^(.+)%.([cm]?[jt]sx?)$")
  if not stem or M.is_test_file(ctx.path) then return nil end
  local apart = ("%s/__tests__/%s"):format(vim.fs.dirname(stem), vim.fs.basename(stem))
  for _, path in ipairs({ stem .. ".spec.", stem .. ".test.", apart .. ".spec.", apart .. ".test.", apart .. "." }) do
    if vim.uv.fs_stat(path .. ext) then return { path = path .. ext } end
  end
  local lines = { 'test("works", () => {', "  expect(1 + 1).toBe(2);", "});" }
  local runner = M.test_runner(ctx.path)
  if runner == "vitest" then
    lines = vim.list_extend({ 'import { expect, test } from "vitest";', "" }, lines)
  elseif not runner then
    return nil
  end
  return { path = stem .. ".test." .. ext, lines = lines }
end

function M.code_file(ctx)
  if not M.is_test_file(ctx.path) then return nil end
  local stem, ext = ctx.path:match("^(.+)%.([^.]+)$")
  stem = stem:gsub("%.test$", ""):gsub("%.spec$", "")
  for _, base in ipairs({ stem, (stem:gsub("/__tests__/", "/")) }) do
    for _, e in ipairs({ ext, "ts", "tsx", "js", "jsx" }) do
      if vim.uv.fs_stat(base .. "." .. e) then return base .. "." .. e end
    end
  end
  return false
end

function M.library(path)
  local pm = project.package_manager(M.root(path) --[[@as string]])
  return { type = ("%s %s "):format(pm, pm == "npm" and "install" or "add") }
end

function M.start()
  return { here = INIT, new = "npm create vite@latest hello", open = "src/main.ts", link = "https://vite.dev/guide/" }
end

M.commands = { { ":LspTypescriptSourceAction", "organise imports, and other whole-file fixes" },
  { ":LspEslintFixAll", "apply ESLint's fixes" } }

M.learn = { { "Learn web development (MDN)", "https://developer.mozilla.org/en-US/docs/Learn_web_development" },
  { "The TypeScript handbook", "https://www.typescriptlang.org/docs/handbook/intro.html" },
  { "Getting started with Vite", "https://vite.dev/guide/" } }

return M
