--- What is there and what is missing for the language of a file: the lines
--- of `:NoetherVim language`.

local M = {}

local language = require("noethervim.language")
local shown = require("noethervim.util").shown

--- Bundles among `keys` that are off.
---@param keys string[]
---@return string[]
local function off(keys)
  local enabled = require("noethervim.catalog.meta").enabled()
  return vim.tbl_filter(function(key) return not enabled[key] end, keys)
end

--- The language's bundle, the ones that run, test and debug with it, and the
--- REPL's where the language has one.
---@param ft string
---@param lang noethervim.Language
---@return noethervim.Check
local function bundles(ft, lang)
  local meta = require("noethervim.catalog.meta")
  local dir, desc = meta.dir(), {}
  for _, b in ipairs(dir and meta.scan(dir) or {}) do desc[b.category .. "." .. b.name] = b.desc end
  local key = language.bundle(ft)
  local all = vim.list_extend({ key }, language.companions())
  local repl = lang.repl and lang.repl[ft] and language.companions("repl") or {}
  local enabled, list = meta.enabled(), {}
  for _, k in ipairs(vim.list_extend(vim.list_slice(all), repl)) do
    list[#list + 1] = { key = k, name = k:match("[^.]+$"), desc = desc[k] or "", optional = vim.tbl_contains(repl, k),
      state = enabled[k] and "on" or require("noethervim.catalog.toggle").in_init(k) and "restart" or "off" }
  end
  return { id = "bundles", state = "ok", text = "", list = list }
end

--- The line of a tool that is not there.
---@param id string
---@param names string[]
---@param how "installing"|"failed"|"later"?
---@return noethervim.Check
local function absent_line(id, names, how)
  local text = table.concat(names, ", ") .. (how == "installing" and " is being installed (:Mason)"
    or " is not installed" .. (how == "failed" and ": the last try failed (:MasonLog says why)"
      or how == "later" and ". It installs at the next start with a connection" or ""))
  return vim.tbl_extend("force", { id = id, state = how == "installing" and "waiting" or "missing", text = text },
    how ~= "installing" and { does = "Open Mason", what = "to install " .. (#names > 1 and "them" or "it"), ex = "Mason" } or {})
end
M.absent_line = absent_line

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
  local absent, configs = {}, vim.lsp.get_configs({ enabled = true, filetype = vim.bo[buf].filetype })
  -- Of a language of yours: nothing is on its way.
  if #configs == 0 and not language.ours(vim.bo[buf].filetype) then
    return { id = "server", state = "note", text = "none is set up for this language",
      buttons = { require("noethervim.inspect.language_plugins").button(vim.bo[buf].filetype, lang.name) } }
  end
  for _, config in ipairs(configs) do
    if servers.present(config.name) == false then absent[#absent + 1] = config.name end
  end
  if #absent == 0 then
    return { id = "server", state = "waiting", text = "no language server is running for this file (:checkhealth vim.lsp)" }
  end
  absent = servers.wanted(absent)
  table.sort(absent)
  return absent_line("server", absent, vim.iter(absent):any(servers.installing) and "installing"
    or vim.g.noethervim_auto_install ~= false and (vim.iter(absent):any(servers.failed) and "failed" or "later") or nil)
end

---@param buf integer
---@return noethervim.Check
local function format(buf)
  local keys = { shown("<Leader>ff"), "format the file" }
  local ok, conform = pcall(require, "conform")
  local there, absent = {}, {}
  for _, f in ipairs(ok and conform.list_formatters_for_buffer(buf) or {}) do
    local name = type(f) == "table" and f[1] or f --[[@as string]]
    -- conform's "ruff_format" is the program ruff.
    table.insert(conform.get_formatter_info(name, buf).available and there or absent, (name:gsub("_format$", "")))
  end
  if #there > 0 then return { id = "format", state = "ok", text = table.concat(there, ", "), keys = { keys } } end
  if #absent > 0 then
    -- Asking about it loaded the formatter plugin, which installs them.
    local mason = require("noethervim.util.mason_install")
    return absent_line("format", absent, vim.g.noethervim_auto_install ~= false
      and (vim.iter(absent):any(mason.failed) and not vim.iter(absent):any(mason.installing) and "failed" or "installing") or nil)
  end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if client:supports_method("textDocument/formatting") then
      return { id = "format", state = "ok", text = "by " .. client.name, keys = { keys } }
    end
  end
  return { id = "format", state = "note", text = "nothing formats this file" }
end

--- A command as you would type it at `cwd`.
---@param cmd string
---@param cwd string
---@return string
local function brief(cmd, cwd)
  return (cmd:gsub(vim.pesc(cwd .. "/"), ""):gsub(vim.pesc(vim.env.HOME or "~"), "~"):gsub("'([%w_./~:-]+)'", "%1"))
end

--- The whole of it, which can be pasted into a shell at `cwd`.
---@param cmd string
---@param cwd string
---@return noethervim.CheckCommand
local function whole(cmd, cwd)
  return { cwd = cwd, cmd = (cmd:gsub("'([%w_./~:@+-]+)'", function(word)
    return (word:gsub("^" .. vim.pesc(cwd .. "/"), ""):gsub("^" .. vim.pesc((vim.env.HOME or "~") .. "/"), "~/"))
  end)) }
end

--- What a run key would do. Calls back: working it out can take a moment.
---@param kind "file"|"project"
---@param buf integer
---@param lang noethervim.Language
---@param ctx noethervim.RunContext
---@param last boolean  the last of the run lines, which has the keys that go with them all
---@param done fun(check: noethervim.Check)
local function run(kind, buf, lang, ctx, last, done)
  -- <Leader>rf is the task-runner bundle's; core has <Leader>rc.
  local task_runner = false
  for _, key in ipairs(language.companions()) do
    if key:find("runner", 1, true) and #off({ key }) == 0 then task_runner = true end
  end
  local check = { id = kind == "file" and "run" or "run project", state = "ok",
    keys = { kind == "file" and { shown(task_runner and "<Leader>rf" or "<Leader>rc"), "run the file" }
      or { shown("<Leader>rp"), "run the project" } } } ---@type noethervim.Check
  local more = last and task_runner and { { shown("<Leader>ra"), "give the program arguments" },
    { "<C-w><C-r>", "show what it printed again, or hide it" } } or {}
  local plans = require("noethervim.run.plan")
  local function shows(plan)
    if plan.cmd then
      check.text = "ready"
      local cwd = plan.cwd or ctx.dir
      check.keys[1][3], check.keys[1][4] = brief(plan.cmd, cwd), whole(plan.cmd, cwd)
    elseif plan.choose then
      check.text = "ready"
      check.keys[1][3] = "asks which: " .. table.concat(vim.tbl_map(function(i) return i.label end, plan.choose.items), ", ")
      if task_runner then table.insert(check.keys, { shown("<Leader>rw"), "choose again which program runs" }) end
    else
      check.state, check.text, check.keys = "note", plan.error or "nothing to run", {}
    end
    vim.list_extend(check.keys, more)
    done(check)
  end
  local function work_out() plans.resolve(kind, buf, vim.schedule_wrap(shows)) end
  if not lang.preview or plans.yours(kind, ctx) then return work_out() end
  lang.preview(ctx, kind, function(preview)
    if not preview then return work_out() end
    check.text, check.keys[1][3] = "ready", preview
    vim.list_extend(check.keys, more)
    done(check)
  end)
end

--- Of testing and debugging, the ones turned on. The others are not to be
--- asked about: asking for a debugger begins to install it.
---@return ("test"|"debug")[]
function M.kinds()
  local on, companions = require("noethervim.catalog.meta").enabled(), language.companions()
  return vim.tbl_filter(function(kind)
    local bundle = vim.tbl_filter(function(key) return key:match("[^.]+$") == kind end, companions)[1]
    return not bundle or on[bundle]
  end, { "test", "debug" })
end

---@param kind "test"|"debug"
---@param buf integer
---@return noethervim.Check
---@param lang noethervim.Language
---@param ctx noethervim.RunContext
---@param outside? boolean  the file is in no project: it has no tests to miss
local function ready(kind, buf, lang, ctx, outside)
  local check = { id = kind == "test" and "tests" or "debug", state = "ok", text = "ready",
    keys = kind == "test" and { { shown("<Leader>tt"), "run the test under the cursor" }, { shown("<Leader>ta"), "run all the tests" },
      { shown("<Leader>tg"), "go to this file's tests, or back to the code" }, { shown("<SearchLeader>t"), "find a test" } }
      or { { shown("<Leader>db"), "set a breakpoint on this line, or remove it" }, { "<F5>", "start the debugger" } } } ---@type noethervim.Check
  -- On in init.lua and not there: the first start had no connection.
  local plugin = require("lazy.core.config").plugins[kind == "test" and "neotest" or "nvim-dap"]
  if plugin and not plugin._.installed then
    return { id = check.id, state = "missing", text = "its plugins are not installed (:Lazy install)" }
  end
  local why, cmd, soon = language.ready(kind, buf)
  -- Yours needs nothing of what NoetherVim's asks for.
  if why and kind == "test" then
    local mine ---@type noethervim.RunPlan?
    language.tests(ctx, function(plan) mine = plan end, true, "yours")
    if mine and not mine.error then
      check.text = "all at once, with " .. mine.says
      check.keys = { { shown("<Leader>ta"), "run all the tests", brief(mine.cmd, mine.cwd), whole(mine.cmd, mine.cwd) } }
      return check
    end
  end
  if not why and kind == "test" then
    language.tests(ctx, function(own)
      if not own or own.each then
        local need, parser = language.parser(ctx.ft)
        if need then
          check.state, check.text, check.keys = "missing", need, nil
          check.does, check.what, check.ex = "Install it", ":TSInstall " .. parser, "TSInstall " .. parser
          return
        end
      end
      if not own then return end
      if own.error then
        check.state, check.text, check.keys = "note", own.error, nil
        return
      end
      if own.each then
        check.keys[2][3], check.keys[2][4] = brief(own.cmd, own.cwd), whole(own.cmd, own.cwd)
        return
      end
      check.text = "all at once, with " .. own.says
      check.keys = { { shown("<Leader>ta"), "run all the tests", brief(own.cmd, own.cwd), whole(own.cmd, own.cwd) } }
      if lang.test_file or lang.code_file then
        table.insert(check.keys, { shown("<Leader>tg"), "go to this file's tests, or back to the code" })
      end
    end, true)
  end
  -- Something to press on every line that says what is missing.
  if why and not cmd and not soon and kind == "test" and lang.root and not lang.root(ctx.path) then
    local start = lang.start(ctx.dir)
    check.buttons = { start.help and { does = "See an example to copy", help = start.help }
      or { does = "Open", what = start.says, link = start.link } }
  end
  if why then
    check.state = soon and "waiting" or outside and kind == "test" and "note" or "missing"
    check.text, check.cmd, check.cwd, check.keys = why, cmd, ctx.root, nil
  end
  return check
end

--- The first test of this file, where it has none yet: begun in a buffer that
--- is nothing on disk until you save it.
---@param lang noethervim.Language
---@param ctx noethervim.RunContext
---@return noethervim.CheckButton?
local function first_test(lang, ctx)
  local file = lang.test_file and lang.test_file(ctx)
  if not (file and file.lines) or file.path ~= ctx.path and vim.uv.fs_stat(file.path) then return nil end
  return { does = "Write a test", what = file.path == ctx.path and "at the end of this file" or "in " .. vim.fs.basename(file.path),
    open = file }
end

--- The keys for sending code to a running interpreter.
---@param lang noethervim.Language
---@param ft string
---@return noethervim.Check?
local function repl(lang, ft)
  local name, key = (lang.repl or {})[ft], language.companions("repl")[1]
  if not name or not key or #off({ key }) > 0 then return nil end
  return { id = "REPL", state = "ok", text = name, keys = { { shown("<Leader>rs"), "start a REPL beside the file" },
    { shown("<LocalLeader>sl"), "send the line to it" } } }
end

--- What the language server does on a key that is easy to miss.
---@param buf integer
---@return noethervim.CardKey[]?
local function edit(buf)
  local keys = {}
  for _, row in ipairs({ { "<F1>", "fix or rework what is under the cursor", "textDocument/codeAction" },
    { "<F2>", "rename it everywhere", "textDocument/rename" } }) do
    if #vim.lsp.get_clients({ bufnr = buf, method = row[3] }) > 0 then keys[#keys + 1] = { row[1], row[2] } end
  end
  return #keys > 0 and keys or nil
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
  add(bundles(ft, lang))
  if checks[1].absent then return update(checks) end
  local ctx, err = require("noethervim.run.plan").context(buf)
  if not ctx then
    add({ id = "file", state = "note", text = err --[[@as string]] })
    return update(checks)
  end
  local place = lang.place(ctx.path)
  if place.project then add({ id = "project", state = "ok", text = place.project }) end
  add(place)
  if lang.library and place.state == "ok" then
    local library = lang.library(ctx.path)
    place.buttons = { { does = library.does, what = library.what, type = library.type, link = library.link, cwd = place.cwd } }
  end
  local serving = server(buf, lang)
  serving.keys = edit(buf)
  add(serving)
  add(format(buf))
  -- A file in no project has none to run, and that line is there already.
  local kinds = place.outside and { "file" } or { "file", "project" }
  for i, kind in ipairs(kinds) do
    local at = #checks + 1
    add({ id = kind == "file" and "run" or "run project", state = "waiting", text = "..." })
    run(kind, buf, lang, ctx, i == #kinds, function(check)
      checks[at] = check
      update(checks)
    end)
  end
  -- A bundle that is off is said once, among the bundles.
  for _, kind in ipairs(M.kinds()) do
    if not lang.knows or lang.knows[kind] then
      local check = ready(kind, buf, lang, ctx, place.outside)
      add(check)
      if kind == "test" and check.state == "ok" then check.buttons = { first_test(lang, ctx) } end
    end
  end
  local interpreter = repl(lang, ft)
  if interpreter then add(interpreter) end
  update(checks)
end

return M
