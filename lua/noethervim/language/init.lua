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
---@field check? fun(path: string): noethervim.Check[]
---@field install? { text: string, link: string }
---@field start? { label: string, here?: string, new?: string, open?: string, needs: string, link: string }[]
---@field learn? { [1]: string, [2]: string }[]

local FILES = { python = "python", rust = "rust", go = "go", gomod = "go", c = "c", cpp = "c", objc = "c",
  cmake = "c", java = "java", javascript = "web", typescript = "web", javascriptreact = "web",
  typescriptreact = "web" }

---@param ft string
---@return noethervim.Language?
function M.get(ft)
  local file = FILES[ft]
  return file and require("noethervim.language." .. file) or nil
end

--- The filetypes a language file covers.
---@return table<string, string>
function M.files() return FILES end

return M
