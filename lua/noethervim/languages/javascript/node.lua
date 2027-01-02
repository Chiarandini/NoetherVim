--- What NoetherVim knows of JavaScript projects: packages and workspaces, the
--- package manager, which test runner and which Node. Running, the test
--- adapters and the debugger all ask here.

local project = require("noethervim.project")

local M = {}

--- package.json at `root`, decoded.
---@param root string
---@return table?
function M.package(root)
  local text = project.read(root .. "/package.json")
  local ok, pkg = pcall(vim.json.decode, text or "")
  return ok and type(pkg) == "table" and pkg or nil
end

local LOCKS = {
  { "pnpm-lock.yaml", "pnpm" }, { "yarn.lock", "yarn" }, { "bun.lock", "bun" }, { "bun.lockb", "bun" },
  { "package-lock.json", "npm" },
}

--- The package manager of the package at `root`: package.json's
--- `packageManager`, else the nearest lockfile (a workspace keeps it above
--- its packages), else npm.
---@param root string
---@return "npm"|"pnpm"|"yarn"|"bun"
function M.package_manager(root)
  local last = project.boundary(root)
  local dir = root ---@type string?
  while dir do
    local pkg = M.package(dir)
    local named = pkg and type(pkg.packageManager) == "string" and pkg.packageManager:match("^(%a+)@")
    if named == "npm" or named == "pnpm" or named == "yarn" or named == "bun" then return named end
    for _, lock in ipairs(LOCKS) do
      if project.exists(dir, lock[1]) then return lock[2] end
    end
    if last(dir) then break end
    dir = vim.fs.dirname(dir)
  end
  return "npm"
end

--- `name` from the nearest node_modules/.bin at or above `path`.
---@param path string
---@param name string
---@return string?
function M.node_bin(path, name)
  local dir = project.up(path, { "node_modules/.bin/" .. name })
  return dir and (dir .. "/node_modules/.bin/" .. name) or nil
end

--- The package `path` is in.
---@param path string
---@return string?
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
function M.workspace(root)
  for dir in project.climb(root, { "package.json", "pnpm-workspace.yaml" }) do
    local yaml, pkg = project.read(dir .. "/pnpm-workspace.yaml"), M.package(dir)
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
  end
  return nil, {}
end

function M.top(path)
  local root = M.root(path)
  return root and (M.workspace(root)) or root
end

--- The workspace around the package at `root`, and then its packages; none
--- outside a workspace.
---@param root string
---@return string[] dirs
function M.packages(root)
  local top, patterns = M.workspace(root)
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
  local pkg = M.package(root) or {}
  if not next(pkg.dependencies or {}) and not next(pkg.devDependencies or {}) then return nil end
  if project.up(root, { "node_modules", ".pnp.cjs" }) then return nil end
  return ("This project's packages are not installed. In %s, run `%s install`.")
    :format(vim.fn.fnamemodify(root, ":~"), M.package_manager(root))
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
  local pkg = M.package(root) or {}
  local script = vim.tbl_get(pkg, "scripts", "test")
  script = type(script) == "string" and script or ""
  local function one(has)
    local vitest, jest = has("vitest"), has("jest")
    return vitest and jest and script:find("jest", 1, true) and "jest" or vitest and "vitest" or jest and "jest" or nil
  end
  local runner = one(function(name) return ((pkg.devDependencies or {})[name] or (pkg.dependencies or {})[name]) ~= nil end)
  -- npm puts what the other packages of a workspace use within reach too.
  if not runner and not script:find("node --test", 1, true) then
    runner = one(function(name) return M.node_bin(path, name) ~= nil end)
  end
  return runner, runner and M.node_bin(path, runner)
end

--- What runs a JavaScript or TypeScript file by itself.
---@param ctx noethervim.RunContext
---@return string? exe, string? error
function M.runner(ctx)
  local typescript = ctx.ft == "typescript"
  local tsx = typescript and M.node_bin(ctx.path, "tsx")
  if tsx then return tsx end
  local node = project.tool("node", ctx.dir)
  local old = typescript and too_old(node)
  if old then
    return nil, ("Node %s is too old to run TypeScript. Update Node, or add tsx: `npm install --save-dev tsx`")
      :format(old)
  end
  return node
end

return M
