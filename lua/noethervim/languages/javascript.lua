--- JavaScript and TypeScript: Node for a file, package.json for a project.

local project = require("noethervim.project")
local js = require("noethervim.languages.javascript.node")
local esc = vim.fn.shellescape

---@type noethervim.LanguageFile
local M = { name = "JavaScript/TypeScript", root = { "package.json" }, top = js.top }

M.install = { text = "Node", exe = "node", link = "https://nodejs.org/en/download" }

M.errors = [[%f(%l\,%c): error %m,%*\sat %.%#(file://%f:%l:%c),%*\sat file://%f:%l:%c,%*\sat %.%#(%f:%l:%c),%*\sat %f:%l:%c,file://%f:%l,%f:%l]]

M.repl = { javascript = "Node" }

M.error_says = "\n%s*(%a*Error[^\n]*: [^\n]+)"

--- npm makes a CommonJS project unless told, where every `import` is an error.
local INIT = "npm init -y && npm pkg set type=module"

--- The script that starts the package at `root`.
---@param root string
---@return string?
local function starts(root)
  local scripts = (js.package(root) or {}).scripts
  if type(scripts) ~= "table" then return nil end
  return scripts.start and "start" or scripts.dev and "dev" or nil
end

local function args(ctx) return ctx.args ~= "" and " " .. ctx.args or "" end

--- A page: the project's server shows it where there is one, and a browser
--- opens the file itself where there is none.
local function page(ctx)
  local root = ctx.root
  if root and next((js.package(root) or {}).scripts or {}) then return nil end
  for _, opener in ipairs({ "open", "wslview", "xdg-open" }) do
    if vim.fn.executable(opener) == 1 then return { cmd = opener .. " " .. esc(ctx.path), takes = false } end
  end
  return { error = "Opening a page needs `xdg-open`, which is not installed." }
end

function M.file(ctx)
  if ctx.ft == "html" then return page(ctx) end
  local root = ctx.root
  if ctx.ft:find("react$") then
    if root then return nil end
    return { error = "JSX needs a project to compile it, and there is no package.json here." }
  end
  local runner, test = js.test_runner(ctx.path)
  if test and js.is_test_file(ctx.path) then
    if runner == "jest" then return { cmd = esc(test) .. " " .. esc(ctx.path), cwd = root, takes = false } end
    return { cmd = esc(test) .. " run " .. esc(ctx.path), cwd = js.vitest_dir(ctx.path), takes = false }
  end
  local typescript = ctx.ft == "typescript"
  if root and js.package_manager(root) == "bun" and vim.fn.executable("bun") == 1
    and not (typescript and js.node_bin(ctx.path, "tsx")) then
    return { cmd = "bun " .. esc(ctx.path) .. args(ctx), cwd = root, takes = ctx.itself }
  end
  local exe, why = js.runner(ctx)
  if not exe then return { error = why } end
  local text = "\n" .. ctx.text()
  local compiled = typescript and not exe:find("tsx$") and (text:find("\n%s*enum%s+%w") or text:find("\n%s*export%s+enum%s")
    or text:find("\n%s*const%s+enum%s") or text:find("\n%s*export%s+const%s+enum%s"))
  return { cmd = esc(exe) .. " " .. esc(ctx.path) .. args(ctx), cwd = root, takes = ctx.itself,
    -- Said and not in the way: a file may need none of them.
    note = root and js.not_installed(root) or compiled and "Node cannot run TypeScript's `enum`. To run this file, add tsx: "
      .. "`npm install --save-dev tsx`" or nil }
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
  local root = ctx.root
  if not root or ctx.ft == "html" or js.not_installed(root) or js.test_runner(ctx.path) then return nil end
  local pm = js.package_manager(root)
  for _, name in ipairs(OTHERS) do
    if project.up(root, { "node_modules/" .. name }) and adapted((name:gsub("^@", ""):gsub("/.*", ""))) then return nil end
  end
  if adapted("neotest-node") or pm == "bun" and adapted("bun") then return nil end
  for _, dir in ipairs({ root, js.top(ctx.path) }) do
    local script = vim.tbl_get(js.package(dir) or {}, "scripts", "test")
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

M.tests = tests_command

function M.ready(kind, ctx)
  if ctx.ft == "html" then
    return kind == "test" and "A page has no tests of its own: run them from a test file."
      or "A page is debugged from the script it loads: <F5> there offers \"The page in a browser\"."
  end
  if vim.fn.executable("node") ~= 1 then return require("noethervim.language").absent("Node", M.install.link) end
  if kind == "debug" then
    local absent, soon = require("noethervim.language.debugger").absent(M.name, "js-debug-adapter")
    return absent, nil, soon
  end
  local root = ctx.root
  if not root then return "JavaScript tests need a project, and there is no package.json here.", INIT end
  local missing = js.not_installed(root)
  if missing then return missing, js.package_manager(root) .. " install" end
  if js.test_runner(ctx.path) or tests_command(ctx) then return nil end
  for _, name in ipairs(OTHERS) do
    if project.up(root, { "node_modules/" .. name }) then return nil end
  end
  local pm = js.package_manager(root)
  local add = ("%s %s vitest"):format(pm, pm == "npm" and "install --save-dev" or "add --dev")
  return "This project has no test runner. To add Vitest: `" .. add .. "`", add
end

function M.project(ctx)
  local root = ctx.root
  if not root then return { error = "No JavaScript project here (looked for package.json)." } end
  local pkg = js.package(root)
  if not pkg then
    return { error = (project.exists(root, "package.json") and "package.json could not be read as JSON: %s/package.json"
      or "There is no package.json in %s."):format(root) }
  end
  local missing = js.not_installed(root)
  if missing then return { error = missing } end
  local pm = js.package_manager(root)
  local function plan(name, dir)
    local rel = vim.fs.relpath(js.top(ctx.path) or root, dir or root) or "."
    local takes = (rel == "." and "" or rel .. " ") .. name
    local given = ctx.given(takes)
    -- npm keeps what follows a script's name for itself unless told.
    return { cmd = pm .. " run " .. esc(name) .. (given ~= "" and (pm == "npm" and " -- " or " ") .. given or ""),
      cwd = dir or root, script = name, args = given, takes = takes }
  end
  local scripts = type(pkg.scripts) == "table" and pkg.scripts or {}
  if starts(root) then return plan(starts(root)) end
  -- A library of a workspace: what the whole, or the others, can start.
  local items = {}
  for _, dir in ipairs(js.packages(root)) do
    local name = starts(dir)
    if name then
      items[#items + 1] = { label = ("%s: %s"):format(js.package(dir).name or vim.fs.basename(dir), name), plan = plan(name, dir) }
    end
  end
  if #items == 1 then return items[1].plan end
  if #items > 1 then return { choose = { prompt = "Start which package?", items = items } } end
  local names = vim.tbl_keys(scripts)
  table.sort(names)
  if #names == 0 then return { error = "Nothing to run: package.json has no scripts." } end
  return { choose = { prompt = "Run which script?",
    items = vim.tbl_map(function(name) return { label = name, plan = plan(name) } end, names) } }
end

function M.toolchain(path)
  -- The Node that runs the file: a version manager may pick another than PATH.
  local exe = path and project.tool("node", vim.fs.dirname(path)) or "node"
  local node = require("noethervim.language").version({ exe, "--version" })
  if not node then
    return { id = "toolchain", state = "missing", text = require("noethervim.language").absent("Node"), absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = "Node " .. node:gsub("^v", "") }
end

function M.place(path, root)
  if not root then
    return { id = "project", state = "note", outside = true, text = "no package.json: this file runs by itself, without packages",
      cmd = INIT, cwd = vim.fs.dirname(path) }
  end
  local pkg, pm = js.package(root), js.package_manager(root)
  if not pkg then return { id = "project", state = "missing", text = "package.json could not be read as JSON", cwd = root } end
  if js.not_installed(root) then
    return { id = "project", state = "missing", text = "its packages are not installed yet", cmd = pm .. " install", cwd = root }
  end
  local function name(dir)
    local its = (js.package(dir) or {}).name
    return type(its) == "string" and its or vim.fs.basename(dir)
  end
  local top = js.workspace(root)
  return { id = "project", state = "ok", cwd = root,
    text = ("%s (%s)"):format(project.described(name(root), top and top ~= root and name(top) or nil), pm) }
end

function M.test_file(ctx)
  local stem, ext = ctx.path:match("^(.+)%.([cm]?[jt]sx?)$")
  if not stem or js.is_test_file(ctx.path) then return nil end
  local apart = ("%s/__tests__/%s"):format(vim.fs.dirname(stem), vim.fs.basename(stem))
  for _, path in ipairs({ stem .. ".spec.", stem .. ".test.", apart .. ".spec.", apart .. ".test.", apart .. "." }) do
    if vim.uv.fs_stat(path .. ext) then return { path = path .. ext } end
  end
  local lines = { 'test("works", () => {', "  expect(1 + 1).toBe(2);", "});" }
  local runner = js.test_runner(ctx.path)
  if runner == "vitest" then
    lines = vim.list_extend({ 'import { expect, test } from "vitest";', "" }, lines)
  elseif not runner then
    return nil
  end
  return { path = stem .. ".test." .. ext, lines = lines }
end

function M.code_file(ctx)
  if not js.is_test_file(ctx.path) then return nil end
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
  local pm = js.package_manager(js.root(path) --[[@as string]])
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
