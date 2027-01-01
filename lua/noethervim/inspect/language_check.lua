--- What is there and what is missing for the language of a file: the lines
--- of `:NoetherVim language`.

local M = {}

local language = require("noethervim.language")

--- Bundles among `keys` that are off.
---@param keys string[]
---@return string[]
local function off(keys)
  local enabled = require("noethervim.catalog.meta").enabled()
  return vim.tbl_filter(function(key) return not enabled[key] end, keys)
end

local function short(keys)
  return table.concat(vim.tbl_map(function(key) return key:match("[^.]+$") end, keys), ", ")
end

--- The language's bundle, and the ones that run, test and debug with it.
---@param ft string
---@return noethervim.Check
local function bundles(ft)
  local key = language.bundle(ft)
  local all = vim.list_extend({ key }, language.companions())
  local missing = off(all)
  if #missing == 0 then return { id = "bundles", state = "ok", text = short(all) } end
  return { id = "bundles", state = "missing", bundles = missing,
    text = (#missing == #all and "off: " or "on in part; still off: ") .. short(missing) }
end

---@param buf integer
---@param lang noethervim.Language
---@return noethervim.Check
local function server(buf, lang)
  local names = {}
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do names[#names + 1] = client.name end
  if #names > 0 then
    table.sort(names)
    return { id = "server", state = "ok", text = table.concat(names, ", ") }
  end
  local own = lang.server and lang.server()
  if own then return own end
  local servers = require("noethervim.inspect.servers")
  local absent = {}
  for _, config in ipairs(vim.lsp.get_configs({ enabled = true, filetype = vim.bo[buf].filetype })) do
    if servers.present(config.name) == false then absent[#absent + 1] = config.name end
  end
  if #absent == 0 then
    return { id = "server", state = "waiting", text = "no language server is running for this file (:checkhealth vim.lsp)" }
  end
  table.sort(absent)
  if vim.iter(absent):any(servers.installing) then
    return { id = "server", state = "waiting", text = table.concat(absent, ", ") .. " is being installed" }
  end
  return { id = "server", state = "missing", text = table.concat(absent, ", ") .. " is not installed. NoetherVim installs "
    .. "it when it starts with a connection; :Mason shows how far it is" }
end

---@param buf integer
---@return noethervim.Check
local function format(buf)
  local key = vim.g.mapleader .. "ff"
  local ok, conform = pcall(require, "conform")
  local there, absent = {}, {}
  for _, f in ipairs(ok and conform.list_formatters_for_buffer(buf) or {}) do
    local name = type(f) == "table" and f[1] or f --[[@as string]]
    -- conform's "ruff_format" is the program ruff.
    table.insert(conform.get_formatter_info(name, buf).available and there or absent, (name:gsub("_format$", "")))
  end
  if #there > 0 then return { id = "format", state = "ok", text = table.concat(there, ", "), key = key } end
  if #absent > 0 then
    -- Asking about it loaded the formatter plugin, which installs them.
    if vim.g.noethervim_auto_install ~= false then
      return { id = "format", state = "waiting", key = key, text = table.concat(absent, ", ")
        .. " is not installed yet. NoetherVim does that now; :Mason shows how far it is" }
    end
    return { id = "format", state = "missing", text = table.concat(absent, ", ") .. " is not installed (:Mason)" }
  end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if client:supports_method("textDocument/formatting") then
      return { id = "format", state = "ok", text = "by " .. client.name, key = key }
    end
  end
  return { id = "format", state = "note", text = "nothing formats this file" }
end

--- What a run key would do. Calls back: working it out can take a moment.
---@param kind "file"|"project"
---@param buf integer
---@param lang noethervim.Language
---@param ctx noethervim.RunContext
---@param done fun(check: noethervim.Check)
local function run(kind, buf, lang, ctx, done)
  -- <Leader>rf is the task-runner bundle's; core has <Leader>rc.
  local task_runner = false
  for _, key in ipairs(language.companions()) do
    if key:find("runner", 1, true) and #off({ key }) == 0 then task_runner = true end
  end
  local check = { id = kind == "file" and "run" or "run project", state = "ok",
    key = vim.g.mapleader .. (kind == "file" and (task_runner and "rf" or "rc") or "rp") }
  local preview = lang.preview and lang.preview(ctx)
  if preview then
    check.text = preview
    return done(check)
  end
  require("noethervim.run").resolve(kind, buf, vim.schedule_wrap(function(plan)
    if plan.cmd then
      local home, cwd = vim.env.HOME or "~", plan.cwd or ctx.dir
      check.text = plan.cmd:gsub(vim.pesc(cwd .. "/"), ""):gsub(vim.pesc(home), "~"):gsub("'([%w_./~:-]+)'", "%1")
    elseif plan.choose then
      check.text = "asks which: " .. table.concat(vim.tbl_map(function(i) return i.label end, plan.choose.items), ", ")
    else
      check.state, check.text, check.key = "note", plan.error or "nothing to run", nil
    end
    done(check)
  end))
end

---@param kind "test"|"debug"
---@param buf integer
---@return noethervim.Check
local function ready(kind, buf)
  local leader = vim.g.mapleader
  local check = { id = kind == "test" and "tests" or "debug", state = "ok", text = "ready",
    key = kind == "test" and leader .. "tt" or leader .. "db, then <F5>" }
  -- On in init.lua and not there: the first start had no connection.
  local plugin = require("lazy.core.config").plugins[kind == "test" and "neotest" or "nvim-dap"]
  if plugin and not plugin._.installed then
    return { id = check.id, state = "missing", text = "its plugins are not installed: :Lazy install fetches them" }
  end
  local why, cmd = language.ready(kind, buf)
  if why then check.state, check.text, check.cmd, check.key = "missing", why, cmd, nil end
  return check
end

--- The lines for `buf`. `update` is called with what is known at once, and
--- again when the rest is; `...` marks a line still being worked out.
---@param buf integer
---@param lang noethervim.Language
---@param update fun(checks: noethervim.Check[])
function M.file(buf, lang, update)
  local ft = vim.bo[buf].filetype
  local name = vim.api.nvim_buf_get_name(buf)
  local checks = { lang.toolchain(name ~= "" and name or nil) } ---@type noethervim.Check[]
  local function add(check) checks[#checks + 1] = check end
  local state = bundles(ft)
  if state.state ~= "ok" then add(state) end
  if checks[1].absent then return update(checks) end
  local ctx, err = require("noethervim.run").context(buf)
  if not ctx then
    add({ id = "file", state = "note", text = err --[[@as string]] })
    return update(checks)
  end
  local place = lang.place(ctx.path)
  add(place)
  if lang.library and place.state == "ok" then
    add({ id = "add library", state = "note", text = lang.library(ctx.path) })
  end
  add(server(buf, lang))
  add(format(buf))
  -- A file in no project has none to run, and that line is there already.
  for _, kind in ipairs(place.outside and { "file" } or { "file", "project" }) do
    local at = #checks + 1
    add({ id = kind == "file" and "run" or "run project", state = "waiting", text = "..." })
    run(kind, buf, lang, ctx, function(check)
      checks[at] = check
      update(checks)
    end)
  end
  local on = require("noethervim.catalog.meta").enabled()
  for _, kind in ipairs({ "test", "debug" }) do
    local bundle = vim.tbl_filter(function(key) return key:match("[^.]+$") == kind end, language.companions())[1]
    -- Said once, on the bundles' own line.
    if not bundle or on[bundle] then add(ready(kind, buf)) end
  end
  update(checks)
end

return M
