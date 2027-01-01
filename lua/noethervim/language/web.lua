--- JavaScript and TypeScript: Node for a file, package.json for a project.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.web: noethervim.Language
local M = { name = "JavaScript/TypeScript",
  fts = { "javascript", "typescript", "javascriptreact", "typescriptreact" } }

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

function M.file(ctx, done)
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
  local tsx = typescript and project.node_bin(ctx.path, "tsx")
  if tsx then return done({ cmd = esc(tsx) .. " " .. esc(ctx.path) .. args(ctx) }) end
  if root and project.package_manager(root) == "bun" and vim.fn.executable("bun") == 1 then
    return done({ cmd = "bun " .. esc(ctx.path) .. args(ctx) })
  end
  local node = project.tool("node", ctx.dir)
  if typescript and not strips_types(node) then
    return done({ error = "This Node is too old to run TypeScript by itself: Node 22.18 or newer does, or add `tsx` "
      .. "to the project (npm install --save-dev tsx)." })
  end
  local text = "\n" .. ctx.text()
  local compiled = typescript and (text:find("\n%s*enum%s+%w") or text:find("\n%s*export%s+enum%s")
    or text:find("\n%s*const%s+enum%s") or text:find("\n%s*export%s+const%s+enum%s"))
  done({ cmd = esc(node) .. " " .. esc(ctx.path) .. args(ctx),
    -- Said and not in the way: a file may need none of them.
    note = root and M.not_installed(root) or compiled and "Node runs TypeScript by removing the types, and `enum` is not only a type. With `tsx` in the "
      .. "project (npm install --save-dev tsx) this file runs." or nil })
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

return M
