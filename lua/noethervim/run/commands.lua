--- What a language runs: the commands its files give for `file`, `project` and
--- `tests`, asked in turn. Yours come first, and one that gives nothing
--- leaves it to NoetherVim's.

local M = {}

local plans = require("noethervim.run.plan")

--- Give `lang` its `file`, `project`, `tests` and `preview`.
---@param lang noethervim.Language
---@param raw noethervim.language.Raw
function M.add(lang, raw)
  local said, own_preview = raw.said, raw.fields.preview

  --- The first answer there is. What goes wrong in one is said, with where.
  ---@param kind "file"|"project"|"tests"
  ---@param ctx noethervim.RunContext
  ---@param only? "yours"|"ours"
  ---@return noethervim.RunPlan?
  local function ask(kind, ctx, only)
    for _, one in ipairs(said[kind] or {}) do
      -- In no project yours is not started either: NoetherVim's says why.
      local skip = one.from == "yours" and kind == "project" and raw.ours and not ctx.root
      if not skip and (not only or one.from == only) then
        local ok, plan = pcall(plans.fill, one.value, kind, ctx)
        if not ok then plan = { error = ("%s, `%s`: %s"):format(one.where, kind, plan), wrong = true } end
        if plan then
          plan.from = one.from
          return plan
        end
      end
    end
  end

  local function project(ctx, only)
    if not ctx.root and not raw.ours then
      local looked = raw.markers and (" (looked for %s)"):format(table.concat(raw.markers, ", ")) or ""
      return { error = ("No %s project here%s."):format(lang.name, looked) }
    end
    return ask("project", ctx, only) or { error = ("lua/languages/%s.lua does not say how to run this project."):format(lang.ft) }
  end

  --- They may wait, so they run in a coroutine; `done` is called at once when
  --- they do not.
  local function answer(fn)
    return function(ctx, done, only) coroutine.wrap(function() done(fn(ctx, only)) end)() end
  end

  lang.file = answer(function(ctx, only) return ask("file", ctx, only) or project(ctx, only) end)
  lang.project = not lang.quiet and answer(project) or nil
  lang.preview = own_preview and function(ctx, kind, done)
    coroutine.wrap(function() done(not ask(kind, ctx, "yours") and own_preview(ctx) or nil) end)()
  end or nil
  lang.tests = said.tests and answer(function(ctx, only)
    local plan = ask("tests", ctx, only)
    -- Yours runs all of them. One by one they are neotest's still, where
    -- NoetherVim has no command of its own.
    if plan and plan.from == "yours" and raw.ours and not plan.error then
      local looking = ctx.looking
      ctx.looking = true
      plan.each = ask("tests", ctx, "ours") == nil
      ctx.looking = looking
    end
    return plan
  end) or nil
end

return M
