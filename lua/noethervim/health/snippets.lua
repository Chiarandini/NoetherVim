--- LuaSnip: what is loaded, from where, and what is switched off.

local h = vim.health

--- The key that opens the snippet files, read from the live keymap table
--- rather than written out, so a rebind is reflected. Returned in press-it
--- form (`<Space>es`); nil when nothing is bound to it.
local function edit_snippets_key()
  local best
  for _, km in ipairs(vim.api.nvim_get_keymap("n")) do
    if (km.rhs or ""):find("LuaSnipEdit", 1, true) then
      if not best or #km.lhs < #best then best = km.lhs end
    end
  end
  return best and vim.fn.keytrans(
    vim.api.nvim_replace_termcodes(best, true, true, true))
end

--- Whether `require(mod)` would find something, without running it: loaded
--- already, on the runtimepath, in a plugin lazy.nvim manages (loaded or
--- not), or on package.path. A plugin whose bundle is off is not managed,
--- and so does not count.
---@param mod string
---@return boolean
local function resolvable(mod)
  if package.loaded[mod] or package.preload[mod] then return true end
  local rel = (mod:gsub("%.", "/"))
  local tails = { ".lua", "/init.lua" }
  for _, tail in ipairs(tails) do
    if #vim.api.nvim_get_runtime_file("lua/" .. rel .. tail, false) > 0 then return true end
  end
  local ok, lazy_config = pcall(require, "lazy.core.config")
  for _, plugin in pairs(ok and lazy_config.plugins or {}) do
    for _, tail in ipairs(tails) do
      if plugin.dir and vim.uv.fs_stat(plugin.dir .. "/lua/" .. rel .. tail) then return true end
    end
  end
  return package.searchpath(mod, package.path) ~= nil
    or package.searchpath(mod, package.cpath) ~= nil
end

--- Why LuaSnip cannot load a snippet file of yours, or nil when it can as
--- far as can be told without running it: a syntax error, or a `require` of
--- a module nothing installed provides.
---@param path string
---@return string[]? advice
local function unloadable(path)
  local _, err = loadfile(path)
  if err then return { err } end
  local src = table.concat(vim.fn.readfile(path), "\n")
  local ok, parser = pcall(vim.treesitter.get_string_parser, src, "lua")
  if not ok then return nil end
  local query = vim.treesitter.query.parse("lua", [[
    (function_call
      name: (identifier) @fn (#eq? @fn "require")
      arguments: (arguments (string content: (string_content) @mod)))
  ]])
  local missing = {}
  for id, node in query:iter_captures(parser:parse()[1]:root(), src) do
    if query.captures[id] == "mod" then
      local mod = vim.treesitter.get_node_text(node, src)
      if not resolvable(mod) and not vim.tbl_contains(missing, mod) then
        missing[#missing + 1] = mod
      end
    end
  end
  if #missing == 0 then return nil end
  return {
    ("It requires %s, which nothing installed provides.")
      :format(table.concat(vim.tbl_map(function(m) return "`" .. m .. "`" end, missing), ", ")),
    "A snippet copied from a plugin needs that plugin. If you turned off the",
    "bundle that installs it, turn it back on, or delete the copies that use it.",
  }
end

-- ── Snippets ──────────────────────────────────────────────────────────
local function issue(r)
  if not r then return "?" end
  return table.concat(vim.tbl_filter(function(x) return x ~= nil end,
    { r.tier or r.collection, r.file, r.name or (r.trigger and (r.trigger .. " #" .. tostring(r.nth))), r.ft and ("ft " .. r.ft), r.kind }), " ")
end

local function snippets()
  h.start("Snippets (LuaSnip, managed by snipdex)")
  local sd_ok, sd = pcall(require, "snipdex")
  if not sd_ok or not sd.active() then
    h.warn("snipdex is not loaded, so no snippet can be switched or copied", {
      "NoetherVim's snippet manager is the plugin snipdex.nvim. :Lazy shows whether it is installed.",
    })
    return
  end
  if not package.loaded["luasnip"] then
    h.info("LuaSnip is not loaded yet. It loads on InsertEnter, and each\n"
      .. "filetype's snippets load the first time you type in such a buffer,\n"
      .. "so nothing is reported until then.")
    return
  end
  local a = sd.audit()

  if require("noethervim.snippets.host").outdated() then
    h.warn("snipdex.nvim is older than this NoetherVim needs", { ":Lazy update snipdex.nvim, then restart." })
  end

  -- The stand-down reason, first: when snipdex cannot attach, no snippet can
  -- be switched, and everything below is moot.
  if a.checks.stood_down then
    h.error("snipdex stood down: " .. a.checks.stood_down, {
      "Collections you switched off as a whole stay off. Every other snippet loads, none can be switched, and copies do not replace.",
      "This follows a LuaSnip change snipdex does not know yet; update snipdex.",
    })
  else
    h.ok(("snipdex is attached (load guard %s)"):format(a.checks.guard == "on" and "on" or ("off: " .. tostring(a.checks.guard))))
  end
  if not a.checks.store_source then
    h.warn("LuaSnip is not recording where snippets come from (loaders_store_source)", {
      "Without it no snippet loaded from a file can be named, so none can be switched on its own.",
    })
  end

  -- The policy file: where choices live, whether it can be read and written.
  local p = a.policy
  if not p.path then
    h.info("your config is off (NOETHERVIM_NO_USER): no snippet choices are read or saved")
  elseif p.status == "damaged" or p.status == "newer" or p.status == "unreadable" then
    h.error(("%s %s"):format(vim.fn.fnamemodify(p.path, ":~"),
      p.status == "newer" and "was written by a newer snipdex" or ("cannot be read"
        .. (p.err and p.err.line and (" (line %d, column %d: %s)"):format(p.err.line, p.err.col or 0, p.err.msg or "") or ""))), {
      "Your last good choices apply meanwhile; switching snippets is refused until the file is fixed.",
    })
  elseif not p.writable then
    h.warn(("%s cannot be written: %s"):format(vim.fn.fnamemodify(p.path, ":~"), p.not_writable or "?"))
  else
    h.ok(("your choices: %s%s"):format(vim.fn.fnamemodify(p.path, ":~"), p.status == "absent" and " (none yet)" or ""))
  end

  -- Collections: tier, value here, counts.
  for _, c in ipairs(a.collections or {}) do
    local n = a.counts[c.id] or { on = 0, off = 0, shadowed = 0, unnamed = 0 }
    local line = ("%s (%s): %d on, %d off, %d shadowed%s%s"):format(c.id, c.tier, n.on, n.off, n.shadowed,
      n.unnamed > 0 and (", %d unnamed"):format(n.unnamed) or "",
      c.loaded and "" or " (not loaded)")
    h.ok(line)
    -- Not a warning: a VS Code collection names editors' ids that no
    -- filetype here uses (friendly-snippets names about fifty), and nothing
    -- can be done about it. Their snippets just load nowhere.
    if c.unknown_languages and #c.unknown_languages > 0 then
      h.info(("%s: VS Code language ids that match no filetype, so their snippets load nowhere: %s"):format(
        c.id, table.concat(c.unknown_languages, ", ")))
    end
  end

  if #(a.repeats or {}) > 0 then
    h.warn("snippets registered twice", vim.list_extend(vim.tbl_map(function(r)
      return ("%s in %s: a second registration (a leftover lazy_load in your config?)"):format(r.collection, r.ft)
    end, a.repeats), { "Each is offered once; the newest is kept. Removing the extra registration saves the work." }))
  end
  if (a.superseded or 0) > 0 then
    h.info(("%d stale snippet instance%s refused on Tab (re-spelled registrations)"):format(a.superseded, a.superseded == 1 and "" or "s"))
  end

  -- Records: pending, orphaned with their lines, invalid.
  local recs = a.records or {}
  if #(recs.orphaned or {}) > 0 then
    h.warn(("%d choice%s no longer find%s its snippet"):format(#recs.orphaned, #recs.orphaned == 1 and "" or "s",
      #recs.orphaned == 1 and "s" or ""), vim.tbl_map(function(o)
        return ("line %s: %s (%s)"):format(tostring(o.line), issue(o.record), o.why or "gone")
      end, recs.orphaned))
  end
  if #(recs.ambiguous or {}) > 0 then
    h.warn(("%d choice%s name more than one snippet and apply to none"):format(#recs.ambiguous, #recs.ambiguous == 1 and "" or "s"),
      vim.tbl_map(function(o) return ("line %s: %s"):format(tostring(o.line), issue(o.record)) end, recs.ambiguous))
  end
  if #(recs.pending or {}) > 0 then
    h.info(("%d choice%s wait for a plugin not installed here"):format(#recs.pending, #recs.pending == 1 and "" or "s"))
  end
  if #(recs.invalid or {}) > 0 then
    h.warn(("%d line%s of snippet-policy.json are not understood and ignored"):format(#recs.invalid, #recs.invalid == 1 and "" or "s"),
      vim.tbl_map(function(i) return ("line %s: %s"):format(tostring(i.line), i.reason or "?") end, recs.invalid))
  end

  -- Copies.
  local cp = a.copies or {}
  if (cp.expired or 0) > 0 then
    h.warn(("%d snippet cop%s out of date"):format(cp.expired, cp.expired == 1 and "y is" or "ies are"),
      { "The original changed since you copied it. SearchLeader+cs, <A-o>, then <A-d> to compare, <A-a> to acknowledge." })
  end
  if (cp.orphaned or 0) > 0 then
    h.warn(("%d cop%s of snippets gone from their plugin"):format(cp.orphaned, cp.orphaned == 1 and "y" or "ies"),
      { "Your copy still works. <A-a> on it unlinks it, leaving a plain snippet of yours." })
  end
  if (cp.identical or 0) > 0 then
    h.info(("%d cop%s unchanged from the original: <A-r> restores the original"):format(cp.identical, cp.identical == 1 and "y is" or "ies are"))
  end
  if (cp.untracked or 0) > 0 then
    h.info(("%d cop%s from before snipdex (untracked): <A-a> on one starts tracking it"):format(cp.untracked, cp.untracked == 1 and "y" or "ies"))
  end
  for at, why in pairs(a.invalid_links or {}) do
    h.warn(("a copy's link replaces nothing: %s"):format(vim.fn.fnamemodify(at, ":~")), { why })
  end

  -- Files of yours LuaSnip could not load.
  for path, err in pairs(a.load_errors or {}) do
    h.warn(("%s cannot load, so none of its snippets work"):format(vim.fn.fnamemodify(path, ":~")),
      unloadable(path) or { tostring(err) })
  end

  -- Collisions.
  for _, c in ipairs(a.collisions or {}) do
    h.info(("`%s` in %s: %d %s snippets at one priority; which expands on Tab is not determined"):format(
      c.trigger, c.ft, #c.ids, c.tier))
  end
  -- One line per trigger, filetype and winner, however many snippets of
  -- that trigger may lose (fxiff for prose and for maths is two).
  local lose, order = {}, {}
  for _, m in ipairs(a.may_lose or {}) do
    local key = table.concat({ m.trigger, m.ft, m.to and m.to.collection or "?" }, "\0")
    if not lose[key] then
      lose[key] = { m = m, n = 0 }
      order[#order + 1] = key
    end
    lose[key].n = lose[key].n + 1
  end
  for _, key in ipairs(order) do
    local m, n = lose[key].m, lose[key].n
    h.info(("`%s` in %s%s may lose to a conditional snippet of a higher tier (%s) where its condition holds"):format(
      m.trigger, m.ft, n > 1 and (" (%d snippets)"):format(n) or "", m.to and m.to.collection or "?"))
  end
  if #(a.low_priorities or {}) > 0 then
    h.info(("%d snippet%s of yours set a priority below 1000; yours win over NoetherVim's and plugins' anyway"):format(
      #a.low_priorities, #a.low_priorities == 1 and "" or "s"))
  end
  for _, r in ipairs(a.runtime_credited_to_user or {}) do
    h.info(("snippets added from code at %s are counted as yours"):format(r.site and vim.fn.fnamemodify(r.site, ":~") or "an unknown place"))
  end

  -- Unnamed, by cause. #1451 only for its own cause.
  for cause, n in pairs(a.unnamed or {}) do
    local advice = { ("They can be switched with their file or collection, not on their own (%s)."):format(cause) }
    if cause == "no source recorded" then
      advice[#advice + 1] = "Upstream fix: https://github.com/L3MON4D3/LuaSnip/pull/1451"
    end
    h.info(("%d snippet%s cannot be named\n%s"):format(n, n == 1 and "" or "s", table.concat(advice, "\n")))
  end

  -- blink's show_condition: the menu's filter does the work either way.
  local ok_b, bc = pcall(require, "blink.cmp.config")
  local prov = ok_b and bc.sources and bc.sources.providers and bc.sources.providers.snippets
  if prov and prov.opts and prov.opts.use_show_condition == false then
    h.info("blink's use_show_condition is off; NoetherVim's menu filter still drops switched-off snippets")
  end

  -- jsregexp backs ECMAScript triggers and the transformations inside
  -- LSP-format snippets. It is compiled by LuaSnip's build step, and when
  -- that step did not run both degrade quietly.
  local js_ok, js = pcall(require, "luasnip.util.jsregexp")
  if js_ok and js then
    h.ok("jsregexp: available, so ECMAScript triggers and snippet transformations work")
  else
    h.warn("jsregexp: not available", {
      "A snippet written with trigEngine = \"ecma\" matches its trigger\n"
        .. "literally instead, and transformations in LSP-format snippets\n"
        .. "are skipped. Lua patterns and vim regexes are unaffected.",
      ":Lazy build LuaSnip rebuilds it, given make and a C compiler.",
    })
  end

  -- Where your own snippets live.
  local mine = sd.user_root()
  if not mine then
    h.info("the user layer is off, so none of your snippets are loaded")
  elseif vim.fn.isdirectory(mine) == 1 then
    local n = #vim.fn.glob(mine .. "/**/*.lua", false, true)
    h.ok(("your snippets: %s (%d file%s)"):format(vim.fn.fnamemodify(mine, ":~"), n, n == 1 and "" or "s"))
    for _, path in ipairs(vim.fn.glob(mine .. "/**/*.lua", false, true)) do
      local advice = (a.load_errors or {})[path] == nil and unloadable(path) or nil
      if advice then
        h.warn(("%s cannot load, so none of its snippets work"):format(vim.fn.fnamemodify(path, ":~")), advice)
      end
    end
  else
    h.info(("your snippets would live in %s, which does not exist yet"):format(vim.fn.fnamemodify(mine, ":~")))
  end
  local key = edit_snippets_key()
  h.info(("%s opens them, and a file a plugin ships opens read-only."):format(key and (key .. " (:LuaSnipEdit)") or ":LuaSnipEdit"))
end

local M = {}

function M.check()
  snippets()
end

return M
