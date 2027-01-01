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
---@field args string   the arguments kept for it, as typed; "" for none
---@field text fun(): string  the file's contents, read once

--- One way to run something. `cmd` is a shell command.
---@class noethervim.RunPlan
---@field cmd? string
---@field cwd? string    where to run it; the file's directory by default
---@field note? string   said beside it: what will not happen, and why
---@field error? string  why there is nothing to run, with what to do about it
---@field build? string    compiled languages: the command that builds the program for the debugger
---@field program? string|fun(stdout: string): string?, string?  what it builds: a path, or where to find it (or why not) from what the build printed
---@field choose? { prompt: string, items: { label: string, plan: noethervim.RunPlan }[] }

---@class noethervim.Check
---@field id string  `toolchain`, `environment`, `tests`, `debug`, ...
---@field state "ok"|"missing"|"waiting"|"note"
---@field text string
---@field why? string  what does not work without it
---@field cmd? string  the command that puts it right, typed into a terminal and not run
---@field cwd? string
---@field link? string

---@class noethervim.Language
---@field name string
---@field fts string[]
---@field root? fun(path: string): string?
---@field file? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan))
---@field project? fun(ctx: noethervim.RunContext, done: fun(plan: noethervim.RunPlan))
---@field debugger? string  a debugger that runs native programs, by its executable
---@field ready? fun(kind: "test"|"debug", ctx: noethervim.RunContext): string?  what stops it before it starts
---@field check? fun(path: string): noethervim.Check[]
---@field install? { text: string, link: string }
---@field start? { label: string, here?: string, new?: string, open?: string, needs: string, link: string }[]
---@field learn? { [1]: string, [2]: string }[]

local FILES = { python = "python", rust = "rust", go = "go", gomod = "go", c = "c", cpp = "c", objc = "c",
  cmake = "c", java = "java", javascript = "web", typescript = "web", javascriptreact = "web",
  typescriptreact = "web", html = "web" }

---@param ft string
---@return noethervim.Language?
function M.get(ft)
  local file = FILES[ft]
  return file and require("noethervim.language." .. file) or nil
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

--- Why testing or debugging the buffer's file cannot start, in a sentence
--- that says what to do; nil when nothing is known to be in the way.
---@param kind "test"|"debug"
---@param buf? integer
---@return string?
function M.ready(kind, buf)
  local ctx, err = require("noethervim.run").context(buf)
  if not ctx then return err end
  local lang = M.get(ctx.ft)
  local bundle, on = M.bundle(ctx.ft)
  if bundle and not on then
    return ("%s %s needs the %s bundle, which is off. :NoetherVim language turns it on."):format(
      kind == "test" and "Testing" or "Debugging", lang and lang.name or ctx.ft, bundle:match("[^.]+$"))
  end
  if not lang then return nil end
  if kind == "debug" and lang.debugger then
    if vim.fn.executable(lang.debugger) ~= 1 then
      return ("The debugger for %s, %s, is not installed. NoetherVim installs it by itself: :Mason shows how far it is.")
        :format(lang.name, lang.debugger)
    end
    local blocked = require("noethervim.language.debug").blocked()
    if blocked then return blocked end
  end
  return lang.ready and lang.ready(kind, ctx) or nil
end

--- The filetypes a language file covers.
---@return table<string, string>
function M.files() return FILES end

return M
