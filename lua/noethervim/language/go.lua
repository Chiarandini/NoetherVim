--- Go: packages, not files.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.go: noethervim.Language
local M = { name = "Go", fts = { "go", "gomod" } }

M.debugger = "dlv"

M.errors = [[%f:%l:%c: %m,%*\s%f:%l +0x%.%#]]

M.error_says = "\n(panic: [^\n]+)"

M.install = { text = "Go", exe = "go", link = "https://go.dev/doc/install" }

function M.root(path) return (project.up(path, { "go.mod" })) end

--- The program in `dir`, by where it is in the module.
local function program(root, dir)
  local rel = vim.fs.relpath(root, dir) or "."
  return rel == "." and vim.fs.basename(root) or rel
end

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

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
  local root = M.root(ctx.path)
  if not root or ("\n" .. text):find("\n//go:build ignore") then
    return done({ cmd = "go run " .. esc(ctx.path) .. args(ctx, ctx.itself), program = ctx.path, takes = ctx.itself })
  end
  local package = package_of(text)
  if ctx.path:find("_test%.go$") or package ~= "main" then
    -- Completion offers the folder's name first, and `go test` then calls it
    -- a success.
    if package and not ctx.path:find("_test%.go$") and ("\n" .. text):find("\nfunc%s+main%s*%(%s*%)") then
      return done({ error = ("Only `package main` runs as a program, and this file says `package %s`. "
        .. "Change that line to `package main`."):format(package) })
    end
    return done({ cmd = "go test -v" })
  end
  -- The package, so that the files beside this one are compiled with it.
  -- From the module's top, where you would type it and where the paths you
  -- give the program begin.
  local rel = vim.fs.relpath(root, ctx.dir) or "."
  local takes = program(root, ctx.dir)
  done({ cmd = "go run " .. (rel == "." and "." or esc("./" .. rel)) .. args(ctx, takes), cwd = root, program = ctx.dir, takes = takes })
end

function M.ready(kind, ctx)
  if vim.fn.executable("go") ~= 1 then return "Go is not installed, or not on your PATH: " .. M.install.link end
  if kind == "test" and not M.root(ctx.path) then
    return "Go tests need a module: `go mod init example.com/name`",
      M.start(ctx.dir).here
  end
  if kind == "debug" then
    local absent, soon = require("noethervim.language.debug").absent("Go", "delve", "dlv")
    return absent, nil, soon
  end
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Go module here (looked for go.mod)." }) end
  if is_main(root) then
    local takes = program(root, root)
    return done({ cmd = "go run ." .. args(ctx, takes), cwd = root, program = root, takes = takes })
  end
  local items = {}
  for _, dir in ipairs(vim.fn.glob(root .. "/cmd/*", true, true)) do
    if is_main(dir) then
      local name = vim.fs.basename(dir)
      local takes = program(root, dir)
      items[#items + 1] = { label = name, plan = { cmd = "go run " .. esc("./cmd/" .. name) .. args(ctx, takes), cwd = root,
        program = dir, takes = takes } }
    end
  end
  if #items == 0 then return done({ cmd = "go test ./...", cwd = root }) end
  if #items == 1 then return done(items[1].plan) end
  done({ choose = { prompt = "Run which command?", items = items } })
end

function M.toolchain()
  local go = require("noethervim.language").version({ "go", "version" })
  if not go then
    return { id = "toolchain", state = "missing", text = "Go is not installed, or not on your PATH", absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = (go:gsub("^go version go", "Go "):gsub(" %S+$", "")) }
end

function M.place(path)
  local root = M.root(path)
  if root then
    local name = (project.read(root .. "/go.mod") or ""):match("module%s+(%S+)")
    return { id = "project", state = "ok", text = "the module " .. (name or vim.fs.basename(root)), cwd = root }
  end
  return { id = "project", state = "missing", outside = true, text = "no module: this file runs by itself, without tests, libraries or other files",
    cmd = M.start(vim.fs.dirname(path)).here, cwd = vim.fs.dirname(path) }
end

function M.test_file(ctx)
  if ctx.path:find("_test%.go$") or not M.root(ctx.path) then return nil end
  local fn = ("\n" .. ctx.text()):match("\nfunc (%u%w*)%(") or "Something"
  return { path = (ctx.path:gsub("%.go$", "_test.go")), lines = { "package " .. (package_of(ctx.text()) or "main"), "",
    'import "testing"', "", ("func Test%s(t *testing.T) {"):format(fn),
    ('\tt.Error("say here what %s should do")'):format(fn), "}" } }
end

function M.code_file(ctx)
  local path, n = ctx.path:gsub("_test%.go$", ".go")
  return n > 0 and (vim.uv.fs_stat(path) and path or false) or nil
end

function M.library() return { type = "go get " } end

function M.start(dir)
  local name = dir and vim.fs.basename(dir):lower():gsub("[^%w_.-]", "-") or "hello"
  return { here = "go mod init example.com/" .. (name ~= "" and name or "hello"),
    new = "mkdir hello && cd hello && go mod init example.com/hello", open = "main.go",
    link = "https://go.dev/doc/tutorial/getting-started" }
end

M.commands = { { ":GoIfErr", "write the `if err != nil`" }, { ":GoAddTag", "add tags to the fields of a struct" },
  { ":GoImpl", "write the methods an interface asks for" }, { ":GoAddTest", "write the test of a function" },
  { ":GoModTidy", "go mod tidy" } }

M.learn = { { "A Tour of Go", "https://go.dev/tour/" },
  { "How to lay out a module", "https://go.dev/doc/modules/layout" } }

return M
