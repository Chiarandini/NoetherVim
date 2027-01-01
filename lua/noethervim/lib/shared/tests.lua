--- Something to do before a neotest adapter runs its tests: build the
--- program, fetch the test runner. For the bundles whose adapter assumes
--- it is done.

local M = {}

--- Counts the runs neotest starts. It asks an adapter about a directory and
--- then about each file below it: one run, for which one build is enough.
M.round = 0

--- The changes below to what a plugin has in its files that found nothing to
--- change: an update of the plugin brought another text. `:checkhealth
--- noethervim` shows them.
M.missed = {} ---@type table<string, string>

--- Change a plugin's text where it has a defect.
---@param plugin string
---@param text string
---@param find string  a Lua pattern
---@param put string
---@param else_ string  what does not work without it
---@return string
function M.patch(plugin, text, find, put, else_)
  local changed, n = text:gsub(find, put)
  M.missed[plugin .. ": " .. else_] = n == 0 and find or nil
  return changed
end

--- For a key about one test, where the project only runs them all.
---@param plan noethervim.RunPlan  a language's `tests`
---@param debug? boolean
---@return string
function M.only_all(plan, debug)
  if debug then return "NoetherVim cannot debug these tests one by one. Press `<F5>` in the file of one to debug that file." end
  return ("NoetherVim cannot run these tests one by one. Press `<Leader>ta` to run them all with `%s`."):format(plan.says)
end

--- What neotest "runs" when nothing should: a process that has ended.
--- Returning no spec instead makes it ask again for every test in the file,
--- and fail with a traceback when the last one is refused too.
local function nothing()
  local output = os.tmpname()
  assert(io.open(output, "w")):close()
  return {
    is_complete = function() return true end,
    result = function() return 0 end,
    output = function() return output end,
    output_stream = function() return function() end end,
    stop = function() end,
    attach = function() end,
  }
end

--- Have `adapter` call `prepare` first. When it answers false, having said
--- why, nothing runs and the tests are marked as skipped.
---@param adapter table
---@param prepare fun(args: table): boolean  runs in one of neotest's tasks, so it may wait
---@return table adapter
function M.before(adapter, prepare)
  local build_spec, results = adapter.build_spec, adapter.results
  adapter.build_spec = function(args)
    if prepare(args) then return build_spec(args) end
    return { command = {}, strategy = nothing, context = { noethervim_refused = true } }
  end
  adapter.results = function(spec, result, tree)
    if not (spec.context and spec.context.noethervim_refused) then return results(spec, result, tree) end
    local skipped = {}
    for _, position in tree:iter() do skipped[position.id] = { status = "skipped" } end
    return skipped
  end
  return adapter
end

return M
