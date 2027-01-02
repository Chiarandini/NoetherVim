--- What NoetherVim knows about programming in each language: how to start a
--- project, how to run a file and the project around it, what has to be in
--- place, and where to learn it. One file each beside this one.
---
--- The run keys, `:NoetherVim language`, `:checkhealth noethervim` and the
--- pages in docs/languages/ all read these, so that they cannot disagree.
--- Loaded when a file of the language is asked about, never at startup.
---
--- No bundle is named here: the bundle for a filetype is the one whose header
--- recommends itself for it (noethervim.catalog.meta).

local M = {}

---@class noethervim.RunContext
---@field path string   absolute path of the file
---@field dir string    directory holding it
---@field ft string
---@field itself string the file as a program of its project: its path there
---@field args string   the arguments kept for it, as typed; "" for none
---@field given fun(program?: string): string  the ones kept for a program, by its plan's `takes`, or for the project
---@field text fun(): string  the file's contents, read once

--- One way to run something. `cmd` is a shell command.
---@class noethervim.RunPlan
---@field cmd? string
---@field cwd? string    where to run it; the file's directory by default
---@field takes? string   the program it starts, by a name of its own in the project: what its arguments are kept for
---@field note? string   said beside it: what will not happen, and why
---@field error? string  why there is nothing to run, with what to do about it
---@field build? string    compiled languages: the command that builds the program for the debugger
---@field program? string|fun(stdout: string): string?, string?  what it builds: a path, or where to find it (or why not) from what the build printed
---@field debug? { program?: string, module?: string, args?: string[] }  interpreted languages: what the debugger starts
---@field script? string   JavaScript: the package.json script it is
---@field args? string     and what it is given
---@field busy? string     what the statusline says while it runs
---@field says? string     a test command in the words you would type: `make test`
---@field choose? { prompt: string, own?: boolean, items: { label: string, plan: noethervim.RunPlan }[] }

---@class noethervim.CardKey
---@field [1] string   the key
---@field [2] string   what it does
---@field [3]? string  with what: the command, the program

---@class noethervim.Check  one line of the language card
---@field id string  `toolchain`, `project`, `tests`, `debug`, ...
---@field state "ok"|"missing"|"waiting"|"note"
---@field text string
---@field cmd? string  the command that puts it right, typed into a terminal and not run
---@field project? string  of a place that is about something else: the project's name, and its workspace's
---@field cwd? string  where; the file's directory by default
---@field link? string  the official page, when no command does it
---@field list? { key: string, name: string, desc: string, state: "on"|"off"|"restart", optional: boolean }[]  the bundles
---@field does? string  what its button is called; the command or the page follows
---@field buttons? noethervim.CheckButton[]  what else can be done there
---@field keys? noethervim.CardKey[]  the keys for it, for a line that is ok
---@field absent? boolean  of a toolchain: none at all, so nothing else can work yet
---@field outside? boolean  of a place: the file is in no project

---@class noethervim.CheckButton  something to press on the card: one of `cmd`, `type`, `open`, `help` and `link`
---@field does? string  what it is called
---@field what? string  what stands beside it, in the place of the command or the page
---@field cmd? string  typed into a terminal and not run
---@field type? string  a command you finish yourself: typed up to where your part begins
---@field open? { path: string, lines?: string[] }  a file to open, with what to begin it with
---@field help? string
---@field link? string
---@field cwd? string

---@class noethervim.Language
---@field name string
---@field fts string[]
---@field root? fun(path: string): string?
---@field top? fun(path: string): string?  the workspace the package at `root` is one of, or `root`
---@field file? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan))
---@field project? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan))
---@field debugger? { package: string, exe?: string }  a debugger that runs native programs: Mason's name for it, and its executable where that has another
---@field ready? fun(kind: "test"|"debug", ctx: noethervim.RunContext): string?, string?, boolean?  what stops it before it starts, and the command that helps
---@field preview? fun(ctx: noethervim.RunContext): string?  what running means, where working out the command would start something
---@field install { text: string, link: string, exe?: string, cmd?: string }  `exe`: the program itself, when `text` is its name
---@field toolchain fun(path?: string): noethervim.Check
---@field server? fun(): noethervim.Check?  its language server, when that is not Mason's to install; nil when it is there
---@field place fun(path: string): noethervim.Check  the project or environment of a file
---@field start fun(dir?: string): { here?: string, new?: string, help?: string, open?: string, link: string, says?: string }  the first command of a project: in `dir`, or in a new folder
---@field errors? string  'errorformat' of what a failed run prints
---@field error_says? string  Lua pattern for what went wrong, where the lines of `errors` name only places; over the whole output, each line after a "\n"
---@field error_last? boolean  the line to go to is the last one of a traceback, not the first
---@field tests? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan?), still?: boolean)  the command for all the project's tests, where neotest cannot list them; nil where it can. `still`: nothing may be started to find out
---@field test_file? fun(ctx: noethervim.RunContext): { path: string, lines?: string[] }?  where the tests of a file go, and how they begin; nil for a test itself
---@field repl? table<string, string>  filetypes with an interpreter to send code to, and its name
---@field library? fun(path: string): noethervim.CheckButton  how a project takes in a library
---@field code_file? fun(ctx: noethervim.RunContext): string|false|nil  of a test file, the code it tests, or false when that is not found; nil for any other file
---@field tests_inside? string  the line where the tests in a file of code begin, as a pattern
---@field commands? { [1]: string, [2]: string }[]  what else its bundle can do
---@field learn { [1]: string, [2]: string }[]
---@field knows? { test: boolean, debug: boolean }  whether it says how to test and debug; one of NoetherVim's own does

local FILES = { python = "python", rust = "rust", go = "go", gomod = "go", c = "c", cpp = "c", objc = "c",
  cmake = "c", java = "java", javascript = "web", typescript = "web", javascriptreact = "web",
  typescriptreact = "web", html = "web" }

---@param ft string
---@return noethervim.Language?
function M.get(ft)
  local file = FILES[ft]
  if file then return require("noethervim.language." .. file) end
  return (require("noethervim.language.user").get(ft))
end

--- The bundle that says it is for filetype `ft` in its header, whether
--- enabled or not.
---@param ft string
---@return string? key, boolean? enabled  `languages.go`
function M.bundle(ft)
  local meta = require("noethervim.catalog.meta")
  local dir = meta.dir()
  for _, b in ipairs(dir and meta.scan(dir) or {}) do
    if b.category == "languages" and vim.tbl_contains(b.recommended or {}, ft) then
      local key = b.category .. "." .. b.name
      return key, meta.enabled()[key] == true
    end
  end
end

--- The sentence for a tool that is not there.
---@param name string
---@param link? string  where to get it
---@return string
function M.absent(name, link)
  return name .. " is not installed, or not on your PATH" .. (link and ": " .. link or "")
end

--- Whether NoetherVim is set up for `ft`: its bundle is on, or there is none
--- to turn on, for a language of yours.
---@param ft string
---@return boolean
function M.on(ft)
  local key, on = M.bundle(ft)
  if key then return on == true end
  return M.get(ft) ~= nil
end

--- The first line of what `cmd --version` prints, or nil when it does not
--- run.
---@param cmd string[]
---@return string?
function M.version(cmd)
  local ok, r = pcall(function() return vim.system(cmd, { text = true }):wait(3000) end)
  if not ok or r.code ~= 0 then return nil end
  return vim.trim((r.stdout or "") .. "\n" .. (r.stderr or "")):match("[^\n]+")
end

--- The languages, by name.
---@return table<string, noethervim.Language>
function M.all()
  local out = {}
  for _, file in pairs(FILES) do
    local lang = require("noethervim.language." .. file)
    out[lang.name] = lang
  end
  for _, ft in ipairs(require("noethervim.config").languages()) do
    local lang = not FILES[ft] and M.get(ft)
    if lang then out[out[lang.name] and ("%s (%s)"):format(lang.name, ft) or lang.name] = lang end
  end
  return out
end

--- The bundles that run, test and debug in every language: the ones whose
--- header says `@companion languages`. Others go with something else.
---@param kind? string
---@return string[] keys
function M.companions(kind)
  local meta = require("noethervim.catalog.meta")
  local dir, out = meta.dir(), {}
  for _, b in ipairs(dir and meta.scan(dir) or {}) do
    if b.companion == (kind or "languages") then out[#out + 1] = b.category .. "." .. b.name end
  end
  return out
end

--- Why testing or debugging the buffer's file cannot start, in a sentence
--- that says what to do; nil when nothing is known to be in the way.
---@param kind "test"|"debug"
---@param buf? integer
---@return string? why, string? cmd, boolean? soon  the command that puts it right, when there is one; whether it is on its way
function M.ready(kind, buf)
  local ctx, err = require("noethervim.run").context(buf)
  if not ctx then return err end
  local lang = M.get(ctx.ft)
  local bundle, on = M.bundle(ctx.ft)
  if bundle and not on then
    return ("%s %s needs the %s bundle. `:NoetherVim language` turns it on."):format(
      kind == "test" and "Testing" or "Debugging", lang and lang.name or ctx.ft, bundle:match("[^.]+$"))
  end
  if not lang then return nil end
  -- The language first: without it there is no use in its debugger.
  if lang.ready then
    local why, cmd, soon = lang.ready(kind, ctx)
    if why then return why, cmd, soon end
  end
  if kind == "debug" and lang.debugger then
    local absent, soon = require("noethervim.language.debugger").absent(lang.name, lang.debugger.package, lang.debugger.exe)
    if absent then return absent, nil, soon end
    local blocked = require("noethervim.language.debugger").blocked()
    if blocked then return blocked end
  end
end

--- How the tests around a file run: with a command, all of them at once, or
--- one by one through neotest, and then `done` gets nil.
---@param ctx noethervim.RunContext
---@param done fun(plan: noethervim.RunPlan?)
---@param still? boolean  to show it only: nothing may be started to find out
function M.tests(ctx, done, still)
  local lang = M.get(ctx.ft)
  if not (lang and lang.tests) then return done(nil) end
  lang.tests(ctx, done, still)
end

--- The filetypes a language file covers, yours included.
---@return table<string, string>
function M.files()
  local files = vim.deepcopy(FILES)
  for _, ft in ipairs(require("noethervim.config").languages()) do files[ft] = files[ft] or "user" end
  return files
end

--- Whether NoetherVim has a description of its own for `ft`.
---@param ft string
---@return boolean
function M.ours(ft) return FILES[ft] ~= nil end

return M
