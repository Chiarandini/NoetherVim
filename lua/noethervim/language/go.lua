--- Go: packages, not files.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.go: noethervim.Language
local M = { name = "Go", fts = { "go", "gomod" } }

M.debugger = "dlv"

M.install = { text = "Go", link = "https://go.dev/doc/install" }

function M.root(path) return (project.up(path, { "go.mod" })) end

local function args(ctx) return ctx.args ~= "" and " " .. ctx.args or "" end

local function package_of(text) return ("\n" .. text):match("\n%s*package%s+([%w_]+)") end

--- Whether `dir` holds a program: a file of `package main` that a build
--- would include.
local function is_main(dir)
  for _, f in ipairs(vim.fn.glob(vim.fn.escape(dir, "[]*?") .. "/*.go", true, true)) do
    local text = not f:find("_test%.go$") and project.read(f) or ""
    if package_of(text) == "main" and not ("\n" .. text):find("\n//go:build ignore") then return true end
  end
  return false
end

function M.file(ctx, done)
  local text = ctx.text()
  if not M.root(ctx.path) or ("\n" .. text):find("\n//go:build ignore") then
    return done({ cmd = "go run " .. esc(ctx.path) .. args(ctx), program = ctx.path })
  end
  if ctx.path:find("_test%.go$") or package_of(text) ~= "main" then return done({ cmd = "go test -v" }) end
  -- The package, so that the files beside this one are compiled with it.
  done({ cmd = "go run ." .. args(ctx), program = ctx.dir })
end

function M.ready(kind, ctx)
  if vim.fn.executable("go") ~= 1 then return "Go is not installed: " .. M.install.link end
  if kind == "test" and not M.root(ctx.path) then
    return "Go tests run in a module, and this file is in none: `go mod init example.com/name` makes its directory one."
  end
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Go module here (looked for go.mod)." }) end
  if is_main(root) then return done({ cmd = "go run ." .. args(ctx), cwd = root }) end
  local items = {}
  for _, dir in ipairs(vim.fn.glob(root .. "/cmd/*", true, true)) do
    if is_main(dir) then
      local name = vim.fs.basename(dir)
      items[#items + 1] = { label = name, plan = { cmd = "go run ./cmd/" .. name .. args(ctx), cwd = root } }
    end
  end
  if #items == 0 then return done({ cmd = "go test ./...", cwd = root }) end
  if #items == 1 then return done(items[1].plan) end
  done({ choose = { prompt = "Run which command?", items = items } })
end

return M
