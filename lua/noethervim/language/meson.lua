--- A Meson project: where it is built, and what it makes. Meson keeps both in
--- the build directory, in files meant to be read (meson-info/).

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.meson: noethervim.BuildSystem
local M = { name = "Meson", exe = "meson", link = "https://mesonbuild.com/Getting-meson.html" }

M.MISSING = "This is a Meson project and `meson` is not installed, or not on your PATH: " .. M.link

--- The project's top directory: the one whose meson.build calls project().
---@param path string
---@return string?
function M.root(path)
  local dir = project.up(path, { "meson.build" })
  while dir do
    local text = "\n" .. (project.read(dir .. "/meson.build") or "")
    if text:find("\n%s*project%s*%(") then return dir end
    local above = vim.fs.dirname(dir)
    dir = above ~= dir and project.up(above, { "meson.build" }) or nil
  end
end

local SETUP = { "meson", "setup", "build" }

--- Where it is built: a directory that was set up, or `build`.
---@param root string
---@return string dir, boolean ready, string[] configure
function M.build_dir(root)
  local info = vim.fn.glob(vim.fn.escape(root, "[]*?") .. "/*/meson-info/intro-targets.json", true, true)[1]
  if info then return vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(info))), true, SETUP end
  return root .. "/build", false, SETUP
end

--- What the project at `root` is called.
---@param root string
---@return string
function M.title(root)
  return ("\n" .. (project.read(root .. "/meson.build") or "")):match("\n%s*project%s*%(%s*'([^']+)'") or vim.fs.basename(root)
end

--- The command that runs all its tests.
---@param ctx noethervim.RunContext
---@param done fun(plan: noethervim.RunPlan?)
function M.tests(ctx, done)
  local root = assert(M.root(ctx.path))
  local dir, ready = M.build_dir(root)
  dir = vim.fs.relpath(root, dir) or dir
  done({ cwd = root, says = "meson test", cmd = (ready and "" or "meson setup " .. esc(dir) .. " && ")
    .. "meson test -C " .. esc(dir) .. " --print-errorlogs" })
end

--- The programs it makes, the ones that are tests last.
---@param dir string  a build directory that is set up
---@return { name: string, path: string, test: boolean, sources: table<string, true> }[]
function M.programs(dir)
  local tests, found = {}, {}
  for _, test in ipairs(project.json(dir .. "/meson-info/intro-tests.json") or {}) do tests[(test.cmd or {})[1] or ""] = true end
  for _, target in ipairs(project.json(dir .. "/meson-info/intro-targets.json") or {}) do
    if target.type == "executable" and target.filename then
      local sources = {}
      for _, group in ipairs(target.target_sources or {}) do
        for _, source in ipairs(group.sources or {}) do sources[vim.fs.normalize(source)] = true end
      end
      found[#found + 1] = { name = target.name, path = target.filename[1], test = tests[target.filename[1]] == true, sources = sources }
    end
  end
  return found
end

local waiting = {} ---@type table<string, fun(err?: string)[]>

--- Set the project at `root` up in its build/. `done` gets what went wrong.
---@param root string
---@param done fun(err?: string)
function M.setup(root, done)
  if waiting[root] then return table.insert(waiting[root], done) end
  waiting[root] = { done }
  local working = require("noethervim.statusline.busy").start("configuring")
  vim.notify("Setting up with Meson: meson setup build")
  vim.system(SETUP, { cwd = root, text = true }, vim.schedule_wrap(function(r)
    local err
    if r.code ~= 0 then
      err = "Meson could not set up this project:\n" .. vim.trim((r.stdout or "") .. (r.stderr or "")):sub(-1500)
    else
      vim.api.nvim_exec_autocmds("User", { pattern = "NoethervimProjectConfigured", modeline = false, data = { root = root } })
    end
    local all = waiting[root]
    waiting[root] = nil
    working()
    for _, one in ipairs(all) do one(err) end
  end))
end

--- What running means for `ctx`: the program its file is in, else the
--- project's. Sets the project up first when nobody has.
---@param ctx noethervim.RunContext
---@param done fun(plan: noethervim.RunPlan)
function M.project(ctx, done)
  local root = assert(M.root(ctx.path))
  if vim.fn.executable(M.exe) ~= 1 then
    return done({ error = M.MISSING })
  end
  local dir, ready = M.build_dir(root)
  local function answer()
    local all = M.programs(dir)
    local function only(keep) return vim.tbl_filter(keep, all) end
    local mine = only(function(t) return t.sources[ctx.path] ~= nil end)
    local own = only(function(t) return not t.test end)
    local items, rel = {}, vim.fs.relpath(root, dir) or dir
    for _, target in ipairs(#mine > 0 and mine or #own > 0 and own or all) do
      local build = ("meson compile -C %s %s"):format(esc(rel), esc(target.name .. ":executable"))
      local given = ctx.given(target.name)
      items[#items + 1] = { label = target.name, plan = { cwd = root, build = build, program = target.path, takes = target.name,
        cmd = ("%s && %s%s"):format(build, esc(target.path), given ~= "" and " " .. given or "") } }
    end
    if #items == 0 then
      return done({ cmd = "meson compile -C " .. esc(rel), cwd = root,
        note = "Built only: this project has no program to run (executable())." })
    end
    if #items == 1 then return done(items[1].plan) end
    done({ choose = { prompt = "Which program?", items = items } })
  end
  if ready then return answer() end
  M.setup(root, function(err)
    if err then return done({ error = err }) end
    answer()
  end)
end

return M
