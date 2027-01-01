--- Whether a language's debugger can start: installed, and allowed to.

local M = {}

--- macOS with Developer Mode off: the system refuses debuggers, each of
--- which then fails in words of its own, or in none. nil when it is on.
---@return string?
function M.blocked()
  if vim.fn.has("mac") ~= 1 or M._allowed then return nil end
  local ok, r = pcall(function() return vim.system({ "DevToolsSecurity", "-status" }, { text = true }):wait(2000) end)
  if ok and (r.stdout or ""):find("disabled", 1, true) then
    return "Debugging on macOS needs Developer Mode: `sudo DevToolsSecurity -enable`"
  end
  M._allowed = true
end

--- Why the debugger of a language is not there, when it is not. Asking gets
--- the installation going where nothing has yet.
---@param name string  the language
---@param package string  Mason's name for it
---@param program? string  its executable, when that has another name
---@return string? why, boolean? soon  whether it is on its way
function M.absent(name, package, program)
  if vim.fn.executable(program or package) == 1 then return nil end
  local mason = require("noethervim.util.mason_install")
  local what = ("%s, the debugger for %s, is"):format(package, name)
  if vim.g.noethervim_auto_install == false then
    return ("%s not installed: `:MasonInstall %s`"):format(what, package), false
  end
  if not mason.installing(package) then mason.ensure({ package }) end
  if require("noethervim.util.notice").seen("install-failed:" .. package) then
    return ("%s not installed: the last try failed (`:MasonLog` says why)."):format(what), false
  end
  return what .. " being installed (`:Mason` shows progress). Try again in a moment.", true
end

return M
