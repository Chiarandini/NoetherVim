--- The arguments a program is given: kept for each program of a project, as
--- you typed them, across sessions.

local M = {}

local project = require("noethervim.project")
local function top_of(path, ft) return require("noethervim.language").top(path, ft) end

local function args_file() return vim.fs.joinpath(vim.fn.stdpath("state") --[[@as string]], "noethervim", "run-args.json") end

local function read_args()
  local ok, all = pcall(vim.json.decode, project.read(args_file()) or "{}")
  return ok and type(all) == "table" and all or {}
end

--- What arguments are kept for: a program of the project, or the file when it
--- is in none.
---@param path string
---@param ft string
---@param program? string  a plan's `takes`; the project as a whole without one
---@return string
local function args_key(path, ft, program)
  local top = top_of(path, ft)
  return top and (program and top .. "#" .. program or top) or path
end

--- The arguments a program of `path`'s project is given, as you typed them.
---@param path string
---@param ft string
---@param program? string
---@return string
function M.of(path, ft, program)
  local args = read_args()[args_key(path, ft, program)]
  return type(args) == "string" and args or ""
end

--- A file as the program it is: its path in the project.
---@param path string
---@param ft string
---@return string
function M.itself(path, ft)
  local top = top_of(path, ft)
  return top and vim.fs.relpath(top, path) or vim.fs.basename(path)
end

--- Arguments as a program gets them, for a debugger, which takes a list. The
--- shell splits them, as it does for a run: quotes, `$HOME` and `*.txt` mean
--- the same in both.
---@param args string
---@param cwd? string
---@return string[]
function M.words(args, cwd)
  if args == "" then return {} end
  local r = vim.system({ "sh", "-c", "printf '%s\\0' " .. args }, { cwd = cwd, text = false }):wait(2000)
  local words = vim.split(r.stdout or "", "\0", { plain = true })
  words[#words] = nil
  return words
end

--- Keep `text` for a program; "" for none.
---@param text string
---@param path string
---@param ft string
---@param program? string
function M.keep(text, path, ft, program)
  local all = read_args()
  all[args_key(path, ft, program)] = text ~= "" and text or nil
  require("noethervim.util").write_state(args_file(), { next(all) and vim.json.encode(all) or "{}" })
end

--- What to call the program they are for.
---@param path string
---@param ft string
---@param program? string
---@return string
function M.name(path, ft, program) return vim.fs.basename(program or args_key(path, ft)) end

return M
