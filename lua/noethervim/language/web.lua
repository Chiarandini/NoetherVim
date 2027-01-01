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

M.install = { text = "Node", link = "https://nodejs.org/en/download" }

function M.root(path) return (project.up(path, { "package.json" })) end

local function args(ctx) return ctx.args ~= "" and " " .. ctx.args or "" end

local versions = {} ---@type table<string, vim.Version|false>

--- Whether this Node runs TypeScript as it is: 22.18, or 23.6 and later.
local function strips_types(node)
  if versions[node] == nil then
    local ok, r = pcall(function() return vim.system({ node, "--version" }, { text = true }):wait(3000) end)
    versions[node] = ok and vim.version.parse(vim.trim(r.stdout or "")) or false
  end
  local v = versions[node]
  -- Not to be asked is not a reason to refuse.
  if not v then return true end
  return vim.version.ge(v, { 23, 6, 0 }) or (v.major == 22 and v.minor >= 18)
end

--- What to say when the packages have not been installed, or nil.
---@param root string
---@return string?
function M.not_installed(root)
  local pkg = project.package(root) or {}
  if not next(pkg.dependencies or {}) and not next(pkg.devDependencies or {}) then return nil end
  if project.up(root, { "node_modules", ".pnp.cjs" }) then return nil end
  return ("This project's packages are not installed yet. In %s: %s install")
    :format(vim.fn.fnamemodify(root, ":~"), project.package_manager(root))
end

--- What runs a JavaScript or TypeScript file by itself.
---@param ctx noethervim.RunContext
---@return string? exe, string? error
function M.runner(ctx)
  local typescript = ctx.ft == "typescript"
  local tsx = typescript and project.node_bin(ctx.path, "tsx")
  if tsx then return tsx end
  local node = project.tool("node", ctx.dir)
  if typescript and not strips_types(node) then
    return nil, "This Node is too old to run TypeScript by itself: Node 22.18 or newer does, or add `tsx` "
      .. "to the project (npm install --save-dev tsx)."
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
  done({ error = "No program was found that opens a page in the browser (xdg-open)." })
end

function M.file(ctx, done)
  if ctx.ft == "html" then return page(ctx, done) end
  local root = M.root(ctx.path)
  if ctx.ft:find("react$") then
    if root then return M.project(ctx, done) end
    return done({ error = "JSX has to be compiled, so this runs through a project (package.json), and there is none here." })
  end
  if ctx.path:find("%.test%.%w+$") or ctx.path:find("%.spec%.%w+$") then
    local vitest, jest = project.node_bin(ctx.path, "vitest"), project.node_bin(ctx.path, "jest")
    if vitest then return done({ cmd = esc(vitest) .. " run " .. esc(ctx.path), cwd = root }) end
    if jest then return done({ cmd = esc(jest) .. " " .. esc(ctx.path), cwd = root }) end
  end
  local typescript = ctx.ft == "typescript"
  if root and project.package_manager(root) == "bun" and vim.fn.executable("bun") == 1
    and not (typescript and project.node_bin(ctx.path, "tsx")) then
    return done({ cmd = "bun " .. esc(ctx.path) .. args(ctx) })
  end
  local exe, why = M.runner(ctx)
  if not exe then return done({ error = why }) end
  local text = "\n" .. ctx.text()
  local compiled = typescript and not exe:find("tsx$") and (text:find("\n%s*enum%s+%w") or text:find("\n%s*export%s+enum%s")
    or text:find("\n%s*const%s+enum%s") or text:find("\n%s*export%s+const%s+enum%s"))
  done({ cmd = esc(exe) .. " " .. esc(ctx.path) .. args(ctx),
    -- Said and not in the way: a file may need none of them.
    note = root and M.not_installed(root) or compiled and "Node runs TypeScript by removing the types, and `enum` is not only a type. With `tsx` in the "
      .. "project (npm install --save-dev tsx) this file runs." or nil })
end

--- The script that starts the project of `path`.
---@param path string
---@return string? root, string? name, string? why
function M.main_script(path)
  local root = M.root(path)
  if not root then return nil, nil, "No JavaScript project here (looked for package.json)." end
  local missing = M.not_installed(root)
  if missing then return root, nil, missing end
  local scripts = (project.package(root) or {}).scripts or {}
  for _, name in ipairs({ "start", "dev" }) do
    if scripts[name] then return root, name end
  end
  return root, nil, "package.json has neither a `start` nor a `dev` script."
end

--- Test runners that are not Vitest or Jest. Their adapter is yours to add,
--- so nothing is said about a project that has one.
local OTHERS = { "@playwright/test", "mocha", "ava", "jasmine", "cypress" }

function M.ready(kind, ctx)
  if ctx.ft == "html" then
    return kind == "test" and "A page has no tests of its own: run them from a test file."
      or "A page is debugged from the script it loads: <F5> there offers \"The page in a browser\"."
  end
  if vim.fn.executable("node") ~= 1 then return "Node is not installed: " .. M.install.link end
  if kind == "debug" then
    if vim.fn.executable("js-debug-adapter") == 1 then return nil end
    return "The debugger, js-debug-adapter, is not installed yet. NoetherVim installs it by itself: :Mason shows how far it is."
  end
  local root = M.root(ctx.path)
  if not root then return "JavaScript tests run in a project, and there is no package.json here." end
  local missing = M.not_installed(root)
  if missing then return missing, project.package_manager(root) .. " install" end
  if project.node_bin(ctx.path, "vitest") or project.node_bin(ctx.path, "jest") then return nil end
  for _, name in ipairs(OTHERS) do
    if project.up(root, { "node_modules/" .. name }) then return nil end
  end
  if ctx.text():find("node:test", 1, true) or ctx.text():find("bun:test", 1, true) then return nil end
  local pm = project.package_manager(root)
  local add = ("%s %s vitest"):format(pm, pm == "npm" and "install --save-dev" or "add --dev")
  return "This project has no test runner yet. Vitest (https://vitest.dev/guide/) is the usual one: " .. add, add
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No JavaScript project here (looked for package.json)." }) end
  local pkg = project.package(root)
  if not pkg then return done({ error = "package.json could not be read as JSON: " .. root .. "/package.json" }) end
  local missing = M.not_installed(root)
  if missing then return done({ error = missing }) end
  local pm = project.package_manager(root)
  local function plan(name)
    -- npm keeps what follows a script's name for itself unless told.
    return { cmd = pm .. " run " .. esc(name) .. (ctx.args ~= "" and (pm == "npm" and " -- " or " ") .. ctx.args or ""),
      cwd = root }
  end
  local scripts = type(pkg.scripts) == "table" and pkg.scripts or {}
  for _, name in ipairs({ "start", "dev" }) do
    if scripts[name] then return done(plan(name)) end
  end
  local names = vim.tbl_keys(scripts)
  table.sort(names)
  if #names == 0 then return done({ error = "package.json has no scripts, so running this project means nothing yet." }) end
  done({ choose = { prompt = "Run which script?",
    items = vim.tbl_map(function(name) return { label = name, plan = plan(name) } end, names) } })
end

function M.toolchain()
  local node = require("noethervim.language").version({ "node", "--version" })
  if not node then
    return { id = "toolchain", state = "missing", text = "Node is not installed", absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = "Node " .. node:gsub("^v", "") }
end

function M.place(path)
  local root = M.root(path)
  if not root then
    return { id = "project", state = "note", outside = true, text = "no package.json here: the file runs by itself, and cannot use a package",
      cmd = INIT, cwd = vim.fs.dirname(path) }
  end
  local pkg, pm = project.package(root), project.package_manager(root)
  if not pkg then return { id = "project", state = "missing", text = "package.json could not be read as JSON", cwd = root } end
  if M.not_installed(root) then
    return { id = "project", state = "missing", text = "its packages are not installed yet", cmd = pm .. " install", cwd = root }
  end
  return { id = "project", state = "ok", text = ("%s (%s)"):format(type(pkg.name) == "string" and pkg.name or vim.fs.basename(root), pm),
    cwd = root }
end

M.repl = { javascript = "Node" }

function M.test_file(ctx)
  local stem, ext = ctx.path:match("^(.+)%.([cm]?[jt]sx?)$")
  if not stem or stem:find("%.test$") or stem:find("%.spec$") then return nil end
  for _, kind in ipairs({ ".spec.", ".test." }) do
    local path = stem .. kind .. ext
    if vim.uv.fs_stat(path) then return { path = path } end
  end
  local lines = { 'test("works", () => {', "  expect(1 + 1).toBe(2);", "});" }
  if project.node_bin(ctx.path, "vitest") then
    lines = vim.list_extend({ 'import { expect, test } from "vitest";', "" }, lines)
  elseif not project.node_bin(ctx.path, "jest") then
    return nil
  end
  return { path = stem .. ".test." .. ext, lines = lines }
end

function M.library(path)
  local pm = project.package_manager(M.root(path) --[[@as string]])
  return ("%s %s <package>"):format(pm, pm == "npm" and "install" or "add")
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
