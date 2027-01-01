--- Work in progress that the statusline's busy slot shows: tests that run, a
--- build the debugger waits for, tools being installed.

local M = {}

---@class noethervim.Work
---@field label string|fun(): string?  what is going on; a function answering nil shows nothing for now
---@field click? fun()  what a click on it opens

local works = {} ---@type noethervim.Work[]

--- Whoever draws the slot starts or stops its animation.
local function changed()
  vim.schedule(function()
    vim.api.nvim_exec_autocmds("User", { pattern = "NoethervimBusy", modeline = false })
    vim.cmd.redrawstatus({ bang = true })
  end)
end

--- Show `label` until the function this returns is called. It may be called
--- twice, and from anywhere.
---@param label string|fun(): string?
---@param click? fun()
---@return fun() done
function M.start(label, click)
  local work = { label = label, click = click } ---@type noethervim.Work
  works[#works + 1] = work
  changed()
  return function()
    for i, one in ipairs(works) do
      if one == work then
        table.remove(works, i)
        return changed()
      end
    end
  end
end

--- Whether anything is going on.
---@return boolean
function M.any() return #works > 0 end

--- What to show: the latest that has something to say.
---@return { label: string, click?: fun() }?
function M.current()
  for i = #works, 1, -1 do
    local work = works[i]
    local says = work.label
    local label = type(says) == "function" and says() or type(says) == "string" and says or nil
    if label then return { label = label, click = work.click } end
  end
end

return M
