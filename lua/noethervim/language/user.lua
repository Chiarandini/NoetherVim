--- The languages you describe in lua/languages/<filetype>.lua, read as
--- NoetherVim describes its own: what you leave out is worked out, or not
--- offered.

local M = {}

local config = require("noethervim.config")
local esc = vim.fn.shellescape

---@class noethervim.UserLanguage
---@field name string  what it is called: `Zig`
---@field install { exe: string, link: string, version?: string }  its main program, the page that says how to get it, and the command that prints its version (`<exe> --version` by default)
---@field root? string[]|fun(path: string): string?  the files at the top of a project, or the directory for a file
---@field start? string  the command that makes the current directory a project
---@field file? noethervim.UserCommand  what `<Leader>rf` runs; what `project` does, when it gives nothing
---@field project? noethervim.UserCommand  what `<Leader>rp` runs
---@field tests? noethervim.UserCommand  what `<Leader>ta` runs. Leave it out when you add a neotest adapter
---@field errors? string  the 'errorformat' of what a failed run prints
---@field debugger? "codelldb"  for a language compiled to native programs, whose `file` or `project` says how to `build` one
---@field learn? { [1]: string, [2]: string }[]  pages to read: a title and a link

--- A command, a plan, or a function that gives either for a file. `{file}`,
--- `{dir}`, `{args}` and `{program}` are filled in.
---@alias noethervim.UserCommand string|noethervim.UserPlan|fun(ctx: noethervim.UserContext): string|noethervim.UserPlan|nil

---@class noethervim.UserPlan
---@field cmd? string  the command; by default `build`, and then the program
---@field build? string  the command that only builds, for the debugger
---@field program? string  what it builds, from `cwd`; for a file, a place in the cache by default
---@field cwd? string  the project, or the directory of the file, by default
---@field note? string  said beside it

---@class noethervim.UserContext
---@field path string  the file
---@field dir string  the directory it is in
---@field root? string  the project it is in
---@field text fun(): string  what is in it

local KINDS = { name = "string", install = "table", root = { "table", "function" }, start = "string", errors = "string",
  file = { "string", "table", "function" }, project = { "string", "table", "function" }, tests = { "string", "table", "function" },
  debugger = "string", learn = "table" }

local PLAN = { cmd = "string", build = "string", program = "string", cwd = "string", note = "string" }

--- What is wrong with a description, or nil.
---@param lang any
---@return string?
local function wrong(lang)
  if type(lang) ~= "table" then return "it has to return a table" end
  for key, value in vim.spairs(lang) do
    local kinds = KINDS[key]
    if not kinds then return ("there is no `%s`"):format(key) end
    kinds = type(kinds) == "table" and kinds or { kinds }
    if not vim.tbl_contains(kinds, type(value)) then
      return ("`%s` has to be a %s"):format(key, table.concat(kinds, " or a "))
    end
  end
  if not lang.name then return "`name` is missing" end
  if type((lang.install or {}).exe) ~= "string" or type(lang.install.link) ~= "string" then
    return "`install` needs `exe` and `link`"
  end
  for _, marker in ipairs(type(lang.root) == "table" and lang.root or {}) do
    if type(marker) ~= "string" then return "`root` has to be a list of file names, or a function" end
  end
  if lang.errors then
    local ok, why = pcall(vim.fn.getqflist, { lines = {}, efm = lang.errors })
    if not ok then return "`errors` is not an 'errorformat': " .. (tostring(why):match("E%d+:.*") or tostring(why)) end
  end
  if lang.debugger and lang.debugger ~= "codelldb" then
    return "`debugger` can only be \"codelldb\". Set another one up in lua/plugins/, with nvim-dap"
  end
  for _, page in ipairs(lang.learn or {}) do
    if type(page) ~= "table" or type(page[1]) ~= "string" or type(page[2]) ~= "string" then
      return "`learn` is a list of `{ title, link }`"
    end
  end
end

--- What you wrote, as a plan that can run.
---@param value noethervim.UserCommand
---@param kind "file"|"project"|"tests"
---@param ctx noethervim.RunContext
---@param root? string
---@return noethervim.RunPlan?
local function plan(value, kind, ctx, root)
  if type(value) == "function" then
    value = value({ path = ctx.path, dir = ctx.dir, root = root, text = ctx.text })
  end
  if value == nil then return nil end
  if type(value) ~= "string" and type(value) ~= "table" then error("it gave a " .. type(value) .. ", not a command or a table", 0) end
  for key, kinds in pairs(PLAN) do
    if type(value) == "table" and value[key] ~= nil and type(value[key]) ~= kinds then
      error(("`%s` has to be a %s"):format(key, kinds), 0)
    end
  end
  local given = type(value) == "table" and value or { cmd = value } ---@type noethervim.UserPlan
  local cwd = kind ~= "file" and root or ctx.dir
  if given.cwd then cwd = given.cwd:find("^[/~]") and vim.fs.normalize(given.cwd) or vim.fs.joinpath(cwd, given.cwd) end
  local takes = kind == "file" and ctx.itself or kind == "project" and "project" or nil
  local args = takes and ctx.given(takes) or ""
  local program = given.program
  if program and program:sub(1, 1) ~= "/" then program = vim.fs.joinpath(cwd, program) end
  if given.build and not program and kind == "file" then program = require("noethervim.run").scratch(ctx.path) end
  local function fill(text)
    if not program and text:find("{program}", 1, true) then error("`{program}` needs `program`, or `build` in `file`", 0) end
    return (text:gsub("{(%a+)}", { file = esc(ctx.path), dir = esc(ctx.dir), args = args, program = program and esc(program) }))
  end
  if not (given.cmd or given.build) then error("a table needs `cmd` or `build`", 0) end
  local build, cmd = given.build and fill(given.build) or nil, given.cmd
  if not cmd then
    cmd = program and build .. " && " .. esc(program) or build
    if program and args ~= "" then cmd = cmd .. " " .. args end
  else
    cmd = fill(cmd .. (args ~= "" and not cmd:find("{args}", 1, true) and " {args}" or ""))
  end
  return { cmd = cmd, build = program and build or nil, program = program, cwd = cwd, takes = takes, note = given.note,
    says = kind == "tests" and vim.trim(((given.cmd or given.build):gsub("{file}", vim.fs.basename(ctx.path)):gsub("{args}", ""))) or nil }
end

---@param ft string
---@param own noethervim.UserLanguage
---@return noethervim.Language
local function read(ft, own)
  local project, language = require("noethervim.project"), require("noethervim.language")
  local markers = type(own.root) == "table" and own.root or nil --[[@as string[]?]]
  ---@type noethervim.Language
  local lang = { name = own.name, fts = { ft }, errors = own.errors,
    install = { text = own.name, exe = own.install.exe, link = own.install.link },
    learn = own.learn or {}, knows = { test = own.tests ~= nil, debug = own.debugger ~= nil },
    debugger = own.debugger and { package = own.debugger } or nil,
    toolchain = function()
      if vim.fn.executable(own.install.exe) ~= 1 then
        return { id = "toolchain", state = "missing", text = language.absent(own.name), absent = true, link = own.install.link }
      end
      local cmd = own.install.version or own.install.exe .. " --version"
      local version = language.version(vim.split(cmd, " +"))
      -- Most print their name with it, Zig only the number.
      if version and not version:lower():find(own.name:lower(), 1, true) then version = own.name .. " " .. version end
      return { id = "toolchain", state = "ok", text = version or own.name }
    end,
    start = function() return { here = own.start, link = own.install.link } end,
  }
  local told = false
  function lang.root(path)
    if type(own.root) ~= "function" then return markers and (project.up(path, markers)) end
    local ok, root = pcall(own.root, path)
    if ok and type(root) == "string" then return vim.fs.normalize(root) end
    -- Asked about at every turn, and said once.
    if not (ok and root == nil) and not told then
      told = true
      vim.notify(("lua/languages/%s.lua, `root`: %s"):format(ft, ok and "it has to return a directory, or nil" or tostring(root)),
        vim.log.levels.WARN, { title = "NoetherVim" })
    end
  end
  function lang.place(path)
    local root = lang.root(path)
    if root then return { id = "project", state = "ok", text = vim.fs.basename(root), cwd = root } end
    return { id = "project", state = "note", outside = true, text = "no project: this file runs by itself", cmd = own.start, cwd = vim.fs.dirname(path) }
  end

  --- Run what you wrote. An error in it is said, with where it is.
  local function ask(kind, ctx)
    local ok, answer = pcall(plan, own[kind], kind, ctx, lang.root(ctx.path))
    if ok then return answer end
    return { error = ("lua/languages/%s.lua, `%s`: %s"):format(ft, kind, answer) }
  end
  function lang.project(ctx, done)
    local looked = markers and (" (looked for %s)"):format(table.concat(markers, ", ")) or ""
    if not lang.root(ctx.path) then return done({ error = ("No %s project here%s."):format(own.name, looked) }) end
    done(ask("project", ctx) or { error = ("lua/languages/%s.lua does not say how to run this project."):format(ft) })
  end
  -- Without one, a file with an interpreter runs as it did before.
  if own.file or not require("noethervim.run").interpreted(ft) then
    function lang.file(ctx, done)
      local answer = ask("file", ctx)
      if answer then return done(answer) end
      lang.project(ctx, done)
    end
  end
  if own.tests then
    function lang.tests(ctx, done) done(ask("tests", ctx)) end
  end
  return lang
end

local known = {} ---@type table<string, { lang?: noethervim.Language, why?: string }>

--- Read the files again when they are next asked about.
function M.forget() known = {} end

---@param ft string
---@return noethervim.Language? lang, string? why  there is a file and it cannot be used
function M.get(ft)
  if known[ft] then return known[ft].lang, known[ft].why end
  local own, why = config.language(ft)
  if own ~= nil then why = wrong(own) end
  known[ft] = { lang = own ~= nil and not why and read(ft, own) or nil, why = why }
  if why then
    vim.notify(("lua/languages/%s.lua is not used: %s."):format(ft, why), vim.log.levels.WARN, { title = "NoetherVim" })
  end
  return known[ft].lang, why
end

return M
