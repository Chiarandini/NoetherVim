--- What NoetherVim knows about programming in each language: how to start a
--- project, how to run a file and the project around it, what has to be in
--- place, and where to learn it. One file each in lua/noethervim/languages/,
--- and yours in lua/languages/, read and put together by language/load.lua.
--- What the bundle of a language needs to know as well is in a directory beside
--- its file: languages/python/project.lua. No language is described here.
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
---@field root? string  the project it is in
---@field text fun(): string  the file's contents, read once
---@field tool fun(name: string): string  a program as mise, asdf, pyenv and the like give it for this directory
---@field ft string
---@field itself string the file as a program of its project: its path there
---@field args string   the arguments kept for it, as typed; "" for none
---@field given fun(program?: string): string  the ones kept for a program, by its plan's `takes`, or for the project
---@field await fun(start: fun(done: fun(answer: any))): any  wait for something that calls back
---@field looking? boolean  of `tests`: it is only to be shown, and nothing may be started to find out

--- What `file`, `project` and `tests` may be: a command, a plan, or a function
--- that gives either, or nil to leave it to what would have run otherwise.
---@alias noethervim.Command string|noethervim.RunPlan|fun(ctx: noethervim.RunContext): string|noethervim.RunPlan|nil

--- One way to run something. In `cmd` and `build`, which are shell commands,
--- `{file}`, `{dir}`, `{args}` and `{program}` are filled in.
---@class noethervim.RunPlan
---@field cmd? string    by default `build`, and then the program
---@field build? string  the command that only builds, for the debugger
---@field program? string|fun(stdout: string): string?, string?  what it builds, from `cwd`; for a file, a place in the cache by default. A function is given what the build printed, and returns the path, or nil and why not
---@field cwd? string    where to run it: the project, or the directory of the file, by default
---@field note? string   said beside it: what will not happen, and why
---@field error? string  why there is nothing to run, with what to do about it
---@field takes? string|false  the program it starts, by a name of its own in the project: what its arguments are kept for. `cmd` then has them already (`ctx.given`). false: it takes none
---@field choose? { prompt: string, own?: boolean, items: { label: string, plan: noethervim.RunPlan }[] }
---@field debug? { program?: string, module?: string, args?: string[] }  interpreted languages: what the debugger starts
---@field script? string   JavaScript: the package.json script it is
---@field args? string     and what it is given
---@field busy? string     what the statusline says while it runs
---@field says? string     a test command in the words you would type: `make test`
---@field each? boolean    of `tests`: neotest runs them one by one as well
---@field from? "config"|"yours"|"ours"  who said it: lua/config.lua, your language file, or NoetherVim's. Filled in
---@field wrong? boolean  the error is a mistake in what was written. Filled in

---@class noethervim.CheckCommand
---@field cmd string  the whole of it, as you would type it at `cwd`
---@field cwd string

---@class noethervim.CardKey
---@field [1] string   the key
---@field [2] string   what it does
---@field [3]? string  with what: the command, the program
---@field [4]? noethervim.CheckCommand  of a command: all of it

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
---@field open? { path: string, lines?: string[]|(fun(): string[]), say?: string }  a file to open, with what to begin it with, and what to do then
---@field ex? string  an Ex command to run
---@field help? string
---@field link? string
---@field cwd? string

--- What a language file returns, yours (lua/languages/) and NoetherVim's
--- (lua/noethervim/languages/). Of yours over one of NoetherVim's, only what you
--- change.
---@class noethervim.LanguageFile
---@field name? string  what it is called: `Zig`
---@field install? { exe?: string, link: string, version?: string, text?: string, cmd?: string }  `exe`, its main program; `link`, the page that says how to get it; `version`, the command that prints its version (`<exe> --version` by default). `text` and `cmd`: what to install, and the command for it
---@field root? string[]|fun(path: string): string?  the files at the top of a project, or the directory for a file
---@field start? string|fun(dir?: string): noethervim.ProjectStart  the command that makes the current directory a project
---@field file? noethervim.Command  what `<Leader>rf` runs; what `project` does, when it gives nothing
---@field project? noethervim.Command  what `<Leader>rp` runs
---@field tests? noethervim.Command  what `<Leader>ta` runs: all of them at once. Leave it out where a neotest adapter lists them
---@field errors? string  the 'errorformat' of what a failed run prints
---@field debugger? "codelldb"|{ package: string, exe?: string }  for a language compiled to native programs, whose `file` or `project` says how to `build` one. A table: Mason's name for the debugger, and its executable where that has another
---@field learn? { [1]: string, [2]: string }[]  pages to read: a title and a link
---
--- The rest may change in any release.
---@field top? fun(path: string): string?  the workspace the package at `root` is one of, or `root`
---@field toolchain? fun(path?: string): noethervim.Check
---@field place? fun(path: string, root?: string): noethervim.Check  the project or environment of a file
---@field server? fun(): noethervim.Check?  its language server, when that is not Mason's to install; nil when it is there
---@field ready? fun(kind: "test"|"debug", ctx: noethervim.RunContext): string?, string?, boolean?  what stops it before it starts, and the command that helps
---@field preview? fun(ctx: noethervim.RunContext): string?  what running means, where working out the command would start something
---@field test_file? fun(ctx: noethervim.RunContext): { path: string, lines?: string[] }?  where the tests of a file go, and how they begin; nil for a test itself
---@field code_file? fun(ctx: noethervim.RunContext): string|false|nil  of a test file, the code it tests, or false when that is not found; nil for any other file
---@field tests_inside? string  the line where the tests in a file of code begin, as a pattern
---@field library? fun(path: string): noethervim.CheckButton  how a project takes in a library
---@field error_says? string  Lua pattern for what went wrong, where the lines of `errors` name only places; over the whole output, each line after a "\n"
---@field error_last? boolean  the line to go to is the last one of a traceback, not the first
---@field repl? table<string, string>  filetypes with an interpreter to send code to, and its name
---@field commands? { [1]: string, [2]: string }[]  what else its bundle can do

--- The first command of a project: in a directory, or in a new folder.
---@alias noethervim.ProjectStart { here?: string, new?: string, help?: string, open?: string, link: string, says?: string }

--- A language as the keys and the card get it: what the files say, with what
--- they left out filled in (language/load.lua).
---@class noethervim.Language: noethervim.LanguageFile
---@field ft string  the filetype that describes it
---@field name string
---@field install { text: string, link: string, exe?: string, cmd?: string }
---@field root fun(path: string): string?
---@field file fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan), only?: "yours"|"ours")
---@field project? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan), only?: "yours"|"ours")
---@field tests? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan?), only?: "yours"|"ours")
---@field toolchain fun(path?: string): noethervim.Check
---@field place fun(path: string): noethervim.Check
---@field start fun(dir?: string): noethervim.ProjectStart
---@field preview? fun(ctx: noethervim.RunContext, kind: noethervim.RunKind, done: fun(what: string?))
---@field debugger? { package: string, exe?: string }
---@field learn { [1]: string, [2]: string }[]
---@field knows? { test: boolean, debug: boolean }  whether it says how to test and debug; one of NoetherVim's own does
---@field quiet boolean  only an interpreter is known: it runs, and there is nothing to say of it

---@param ft string
---@return noethervim.Language?
function M.get(ft) return (require("noethervim.language.load").get(ft)) end

--- The same, without the ones of which only the interpreter is known.
---@param ft string
---@return noethervim.Language?
function M.described(ft)
  local lang = M.get(ft)
  return lang and not lang.quiet and lang or nil
end

--- The project a file is in, by its own language.
---@param path string
---@param ft string
---@return string?
function M.own_root(path, ft)
  local lang = M.get(ft)
  return lang and lang.root(path) or nil
end

--- The root of the project a file of filetype `ft` belongs to: the nearest
--- marker of its own language, so a Python script under a package.json is not
--- a JavaScript project's. Falls back to the repository.
---@param path string
---@param ft string
---@return string?
function M.root(path, ft)
  return M.own_root(path, ft) or (require("noethervim.project").up(path, { ".git" }))
end

--- Where the project as a whole begins: a workspace, for a package of one.
---@param path string
---@param ft string
---@return string?
function M.top(path, ft)
  local lang = M.get(ft)
  return lang and lang.top and lang.top(path) or M.root(path, ft)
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
  return M.described(ft) ~= nil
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

--- The languages, by name, without the ones of which only the interpreter is
--- known.
---@return table<string, noethervim.Language>
function M.all()
  local out = {}
  for _, ft in ipairs(M.filetypes()) do
    local lang = M.described(ft)
    -- Not the ones another describes: C++ is with C.
    if lang and lang.ft == ft then
      out[out[lang.name] and ("%s (%s)"):format(lang.name, ft) or lang.name] = lang
    end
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
  local ctx, err = require("noethervim.run.plan").context(buf)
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

--- What keeps tests from being found one by one in a file of `ft`: they are
--- read with treesitter.
---@param ft string
---@return string? why, string? parser  the name `:TSInstall` takes
function M.parser(ft)
  local parser, lang = vim.treesitter.language.get_lang(ft) or ft, M.get(ft)
  if #vim.api.nvim_get_runtime_file("parser/" .. parser .. ".*", false) > 0 then return nil end
  return "finding tests needs the treesitter parser for " .. (lang and lang.name or ft), parser
end

--- How the tests around a file run: with a command, all of them at once, or
--- one by one through neotest, and then `done` gets nil.
---@param ctx noethervim.RunContext
---@param done fun(plan: noethervim.RunPlan?)
---@param still? boolean  to show it only: nothing may be started to find out
---@param only? "yours"|"ours"
function M.tests(ctx, done, still, only)
  local lang = M.get(ctx.ft)
  if not (lang and lang.tests) then return done(nil) end
  ctx.looking = still
  lang.tests(ctx, done, only)
end

--- The filetypes that are described, yours included, in order. NoetherVim's
--- come first. No file is read for it.
---@param all? boolean  the ones of which only the interpreter is known too
---@return string[]
function M.filetypes(all)
  local load = require("noethervim.language.load")
  local ours, fts = load.ours(), {}
  local yours = {}
  for _, ft in ipairs(require("noethervim.config").languages()) do yours[ft] = true end
  for ft in vim.spairs(ours) do
    if all or not load.quiet(ft) or yours[ft] then fts[#fts + 1] = ft end
  end
  for ft in vim.spairs(yours) do
    if not ours[ft] then fts[#fts + 1] = ft end
  end
  return fts
end

--- Whether NoetherVim has a description of its own for `ft`, beyond its
--- interpreter.
---@param ft string
---@return boolean
function M.ours(ft)
  local load = require("noethervim.language.load")
  return load.ours()[ft] == true and not load.quiet(ft)
end

return M
