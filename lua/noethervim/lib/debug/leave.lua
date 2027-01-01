--- A step past the end of your code runs on. After the last line of main()
--- comes what called it: the C runtime, Go's scheduler, Rust's `lang_start`,
--- often without a source, so as assembly. Debuggers stop there, line after
--- line, until the program is really over.

local M = {}

local NOT_YOURS = { "/node_modules/", "/site-packages/", "/.cargo/registry/", "/go/pkg/mod/" }

--- Whether one of `frames` is in a file below one of `dirs`.
---@param frames table[]  dap.StackFrame[]
---@param dirs string[]
---@return boolean
local function yours(frames, dirs)
  for _, frame in ipairs(frames) do
    local path = vim.fs.normalize((frame.source or {}).path or "")
    local other = vim.iter(NOT_YOURS):any(function(part) return path:find(part, 1, true) ~= nil end)
    if not other and vim.iter(dirs):any(function(dir) return vim.startswith(path, dir .. "/") end) then return true end
  end
  return false
end

--- Where your code is: the project of the file the program first stopped in,
--- and the directory the program runs in.
---@param session table
---@param frames table[]
---@return string[]
local function places(session, frames)
  local dirs = {}
  local path = frames[1] and (frames[1].source or {}).path
  if path and vim.uv.fs_stat(path) then
    path = vim.fs.normalize(path)
    dirs[1] = require("noethervim.project").top(path, vim.filetype.match({ filename = path }) or "") or vim.fs.dirname(path)
  end
  local cwd = session.config.cwd
  if type(cwd) == "string" and vim.fn.isdirectory(cwd) == 1 then dirs[#dirs + 1] = vim.fs.normalize(cwd) end
  return dirs
end

---@param dap table  the plugin, from the bundle that has it
function M.setup(dap)
  local seen = setmetatable({}, { __mode = "k" }) ---@type table<table, { dirs?: string[], reason: table, yours: table }>
  local function of(session)
    seen[session] = seen[session] or { reason = {}, yours = {} }
    return seen[session]
  end
  dap.listeners.before.event_stopped["noethervim_leave"] = function(session, body)
    if body.threadId then of(session).reason[body.threadId] = body.reason end
  end
  -- Before nvim-dap jumps to the frame: it does not when the thread runs again.
  dap.listeners.before.stackTrace["noethervim_leave"] = function(session, err, response, request)
    local thread = request and request.threadId
    if err or not response or not thread or session.stopped_thread_id ~= thread then return end
    local known, frames = of(session), response.stackFrames or {}
    known.dirs = known.dirs or places(session, frames)
    local was, is = known.yours[thread], yours(frames, known.dirs)
    known.yours[thread] = is
    if was and not is and known.reason[thread] == "step" then session:_step("continue") end
  end
end

return M
