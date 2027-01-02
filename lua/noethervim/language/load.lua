--- Reads what describes a language, NoetherVim's own and yours alike:
---
---   lua/noethervim/languages/<filetype>.lua    NoetherVim's
---   lua/languages/<filetype>.lua               yours, laid over it
---
--- Each returns a table of fields (noethervim.LanguageFile), or the filetype
--- of another that describes it. A field of yours replaces NoetherVim's; a
--- function of yours that returns nil leaves it as it was. What neither says
--- is filled in here, and the result is a noethervim.Language.

local M = {}

local config, project = require("noethervim.config"), require("noethervim.project")

--- The fields, and the types each may have. The first ten are for everybody;
--- the others are what NoetherVim's own needed, and may change.
local COMMAND = { "string", "table", "function" }
M.FIELDS = {
  name = { "string" }, install = { "table" }, root = { "table", "function" }, start = { "string", "function" },
  file = COMMAND, project = COMMAND, tests = COMMAND,
  errors = { "string" }, debugger = { "string", "table" }, learn = { "table" },

  top = { "function" }, toolchain = { "function" }, place = { "function" }, server = { "function" },
  ready = { "function" }, preview = { "function" }, test_file = { "function" }, code_file = { "function" },
  library = { "function" }, tests_inside = { "string" }, error_says = { "string" }, error_last = { "boolean" },
  repl = { "table" }, commands = { "table" },
}
local COMMANDS = { file = true, project = true, tests = true }

--- NoetherVim's that only name an interpreter. They run, and nothing else is
--- made of them: no card, and no message on your first shell script.
local QUIET = { lua = true, ruby = true, julia = true, perl = true, php = true, r = true, sh = true, bash = true, zsh = true }

local DIR = vim.fs.joinpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, "S").source:sub(2)))), "languages")

local ours ---@type table<string, true>?

--- The filetypes NoetherVim describes.
---@return table<string, true>
function M.ours()
  if not ours then
    ours = {}
    for name in vim.fs.dir(DIR) do
      if name:sub(-4) == ".lua" then ours[name:sub(1, -5)] = true end
    end
  end
  return ours
end

--- Whether `ft` is one of those that only name an interpreter.
---@param ft string
---@return boolean
function M.quiet(ft) return QUIET[ft] == true end

--- What is wrong with a file, or nil.
---@param lang any
---@param whole boolean  it describes the language alone, and is laid over nothing
---@return string?
function M.wrong(lang, whole)
  if type(lang) ~= "table" then return "it has to return a table" end
  for key, value in vim.spairs(lang) do
    local kinds = M.FIELDS[key]
    if not kinds then return ("there is no `%s`"):format(key) end
    if not vim.tbl_contains(kinds, type(value)) then
      return ("`%s` has to be a %s"):format(key, table.concat(kinds, " or a "))
    end
  end
  if whole and not lang.name then return "`name` is missing" end
  local install = lang.install
  if (whole or install) and (type((install or {}).link) ~= "string" or type(install.exe) ~= "string" and type(install.text) ~= "string") then
    return "`install` needs `exe` and `link`"
  end
  for _, marker in ipairs(type(lang.root) == "table" and lang.root or {}) do
    if type(marker) ~= "string" then return "`root` has to be a list of file names, or a function" end
  end
  if lang.errors then
    local ok, why = pcall(vim.fn.getqflist, { lines = {}, efm = lang.errors })
    if not ok then return "`errors` is not an 'errorformat': " .. (tostring(why):match("E%d+:.*") or tostring(why)) end
  end
  if type(lang.debugger) == "string" and lang.debugger ~= "codelldb" then
    return "`debugger` can only be \"codelldb\". Set another one up in lua/plugins/, with nvim-dap"
  end
  for _, page in ipairs(lang.learn or {}) do
    if type(page) ~= "table" or type(page[1]) ~= "string" or type(page[2]) ~= "string" then
      return "`learn` is a list of `{ title, link }`"
    end
  end
end

-- ── Putting the two together ─────────────────────────────────────────

---@param ft string
---@param text string
local function say(ft, text)
  vim.notify(("lua/languages/%s.lua %s"):format(ft, text), vim.log.levels.WARN, { title = "NoetherVim" })
end

--- A function of yours with `before` behind it: what that gave, where yours
--- gives nil or fails. A failure is said once.
---@param ft string
---@param key string
---@param mine function
---@param before function?
---@param returns? string  the only type it may give, besides nil
local function over(ft, key, mine, before, returns)
  local told = false
  return function(...)
    local all = vim.F.pack_len(pcall(mine, ...))
    local good = all[1] and (all[2] == nil or not returns or type(all[2]) == returns)
    if not good and not told then
      told = true
      say(ft, ("is not used for `%s`: %s"):format(key, all[1] and "it has to return a " .. returns .. ", or nil" or tostring(all[2])))
    end
    if good and all[2] ~= nil then return unpack(all, 2, all.n) end
    if before then return before(...) end
  end
end

--- The markers of a project, as the function they stand for.
local function rooted(root)
  if type(root) ~= "table" then return root end
  return function(path) return (project.up(path, root)) end
end

--- What was written for a language, with who wrote it: for the commands, all
--- that were given, the first to ask first.
---@class noethervim.language.Raw
---@field fields noethervim.LanguageFile
---@field said table<string, { value: noethervim.Command, where: string }[]>
---@field markers? string[]
---@field ours boolean  NoetherVim has more to say of it than its interpreter
---@field yours boolean

---@param raw? noethervim.language.Raw
---@param file noethervim.LanguageFile
---@param ft string
---@param yours boolean
---@return noethervim.language.Raw
local function lay(raw, file, ft, yours)
  raw = raw or { fields = {}, said = {}, ours = false, yours = false }
  local out = { fields = vim.tbl_extend("force", {}, raw.fields), said = vim.tbl_extend("force", {}, raw.said), markers = raw.markers,
    ours = raw.ours or not yours and not QUIET[ft], yours = raw.yours or yours }
  local where = (yours and "lua/languages/%s.lua" or "lua/noethervim/languages/%s.lua"):format(ft)
  for key, value in pairs(file) do
    if COMMANDS[key] then
      -- The one before is kept: a function of yours may leave it to that, and
      -- the debugger builds with it where yours only runs.
      out.said[key] = vim.list_extend({ { value = value, where = where } }, out.said[key] or {})
    else
      if key == "root" then out.markers, value = type(value) == "table" and value or nil, rooted(value) end
      if yours and type(file[key]) == "function" then value = over(ft, key, value, out.fields[key], key == "root" and "string" or nil) end
      out.fields[key] = value
    end
  end
  return out
end

-- ── What is left out ─────────────────────────────────────────────────

--- The language, whole: what was not written is worked out from what was.
---@param ft string
---@param raw noethervim.language.Raw
---@return noethervim.Language
local function finish(ft, raw)
  local language, plans = require("noethervim.language"), require("noethervim.run.plan")
  local own, said = raw.fields, raw.said
  local lang = vim.tbl_extend("force", {}, own) ---@type noethervim.Language
  lang.ft, lang.learn = ft, own.learn or {}
  lang.install = vim.tbl_extend("keep", {}, own.install, { text = own.name })
  lang.knows = not raw.ours and { test = said.tests ~= nil, debug = own.debugger ~= nil } or nil
  lang.debugger = type(own.debugger) == "string" and { package = own.debugger } or own.debugger --[[@as table?]]
  lang.quiet = not raw.ours and not raw.yours

  function lang.root(path)
    local root = own.root and own.root(path) --[[@as string?]]
    return root and vim.fs.normalize(root) or nil
  end
  function lang.start(dir)
    if type(own.start) == "function" then return own.start(dir) end
    return { here = own.start, link = lang.install.link }
  end
  lang.toolchain = own.toolchain or function()
    local exe = own.install.exe --[[@as string]]
    if vim.fn.executable(exe) ~= 1 then
      return { id = "toolchain", state = "missing", text = language.absent(own.name), absent = true, link = own.install.link }
    end
    local version = language.version(vim.split(own.install.version or exe .. " --version", " +"))
    -- Most print their name with it, Zig only the number.
    if version and not version:lower():find(own.name:lower(), 1, true) then version = own.name .. " " .. version end
    return { id = "toolchain", state = "ok", text = version or own.name }
  end
  function lang.place(path)
    local root = lang.root(path)
    local place = own.place and own.place(path, root)
    if place then return place end
    if root then return { id = "project", state = "ok", text = vim.fs.basename(root), cwd = root } end
    local start = lang.start(vim.fs.dirname(path))
    return { id = "project", state = "note", outside = true, text = "no project: this file runs by itself", cmd = start.here,
      cwd = vim.fs.dirname(path) }
  end

  local function mine(one) return one.where:find("^lua/languages/") ~= nil end
  --- The first answer there is. What goes wrong in one is said, with where.
  ---@param kind "file"|"project"|"tests"
  ---@param ctx noethervim.RunContext
  ---@param whose? "yours"|"ours"  only the commands one of us wrote
  ---@return noethervim.RunPlan?
  local function ask(kind, ctx, whose)
    for _, one in ipairs(said[kind] or {}) do
      local yours = mine(one)
      -- In no project yours is not started either: NoetherVim's says why.
      local skip = yours and kind == "project" and raw.ours and not ctx.root
      if not skip and (not whose or yours == (whose == "yours")) then
        local ok, plan = pcall(plans.fill, one.value, kind, ctx)
        if not ok then plan = { error = ("%s, `%s`: %s"):format(one.where, kind, plan) } end
        if plan then
          plan.yours = yours and raw.ours or nil
          return plan
        end
      end
    end
  end
  local function project_plan(ctx, whose)
    if not ctx.root and not raw.ours then
      local looked = raw.markers and (" (looked for %s)"):format(table.concat(raw.markers, ", ")) or ""
      return { error = ("No %s project here%s."):format(own.name, looked) }
    end
    return ask("project", ctx, whose) or { error = ("lua/languages/%s.lua does not say how to run this project."):format(ft) }
  end
  --- They may wait, so they run in a coroutine; `done` is called at once when
  --- they do not.
  local function answer(fn)
    return function(ctx, done, whose) coroutine.wrap(function() done(fn(ctx, whose)) end)() end
  end
  if not lang.quiet then lang.project = answer(project_plan) end
  lang.file = answer(function(ctx, whose) return ask("file", ctx, whose) or project_plan(ctx, whose) end)
  lang.preview = own.preview and function(ctx, kind, done)
    coroutine.wrap(function() done(not ask(kind, ctx, "yours") and own.preview(ctx) or nil) end)()
  end or nil
  if said.tests then
    lang.tests = answer(function(ctx)
      local plan = ask("tests", ctx)
      -- Yours runs all of them. One by one they are neotest's still, where
      -- NoetherVim has no command of its own.
      if plan and plan.yours and not plan.error then
        local looking = ctx.looking
        ctx.looking = true
        plan.each = ask("tests", ctx, "ours") == nil
        ctx.looking = looking
      end
      return plan
    end)
  end
  return lang
end

-- ── Reading ──────────────────────────────────────────────────────────

---@class noethervim.language.Entry
---@field raw? noethervim.language.Raw
---@field lang? noethervim.Language
---@field stamp? string  of your file, when it was read
---@field of? string     the filetype yours leaves it to
---@field why? string    yours cannot be used

local shipped = {} ---@type table<string, noethervim.language.Entry>
local known = {} ---@type table<string, noethervim.language.Entry>

--- Read every file again when it is next asked about.
function M.forget() known = {} end

--- What NoetherVim says of `ft`, by itself or through the filetype that
--- describes it.
---@param ft string
---@return noethervim.language.Entry
local function ours_of(ft)
  if not M.ours()[ft] then return {} end
  local file = require("noethervim.languages." .. ft)
  if type(file) == "string" then return ours_of(file) end
  if not shipped[ft] then
    local raw = lay(nil, file, ft, false)
    shipped[ft] = { raw = raw, lang = finish(ft, raw) }
  end
  return shipped[ft]
end

local reading = {} ---@type table<string, true>

--- What is known of `ft`. Your file is read again when it has changed since,
--- and changes only the filetype it is named after.
---@param ft string
---@return noethervim.language.Entry
local function look(ft)
  local stamp, base = config.language_stamp(ft), ours_of(ft)
  -- Two files of yours can name each other.
  if reading[ft] then return {} end
  local before = known[ft]
  if before and before.stamp == stamp and not before.of then return before end

  local entry = { raw = base.raw, lang = base.lang, stamp = stamp } ---@type noethervim.language.Entry
  known[ft] = entry
  local mine, why = config.language(ft)
  if type(mine) == "string" then
    reading[ft] = true
    local other = look(mine)
    reading[ft] = nil
    if other.raw then
      entry.raw, entry.lang, entry.of = other.raw, other.lang, mine
      return entry
    end
    why = ("there is no language `%s`"):format(mine)
  elseif mine ~= nil then
    why = M.wrong(mine, base.raw == nil)
  end
  if why then
    entry.why = why
    say(ft, "is not used: " .. why .. ".")
  elseif mine ~= nil then
    entry.raw = lay(base.raw, mine, ft, true)
    entry.lang = finish(ft, entry.raw)
  end
  return entry
end

---@param ft string
---@return noethervim.Language? lang, string? why  your file cannot be used
function M.get(ft)
  if not ft:find("^[%w_.-]+$") then return nil end
  local entry = look(ft)
  return entry.lang, entry.why
end

return M
