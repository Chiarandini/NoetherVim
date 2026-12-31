--- NoetherVim as snipdex's host (docs/design/snippets.md §15): the options
--- it sets snipdex up with, NoetherVim's own default records, the words for
--- snipdex's notices, the keys a snippet file gets, and the converter's
--- inputs. snipdex owns the mechanism (which snippets exist, what is on, what
--- a copy replaces); this module only says it NoetherVim's way.
---
--- NOETHERVIM'S DEFAULTS (layer 2, §15.3)
--- The filetypes NoetherVim curates are those its own collections serve
--- (NoetherVim-tex): there, a plugin's snippets start off, so a third-party
--- `iff` never competes with NoetherVim-tex's. And a plugin's autosnippets
--- start held back everywhere, since they fire as you type. Both are
--- defaults: one press in the snippet picker overrides either, and
--- `snippets.third_party` in config.lua turns either off for good.

local M = {}

--- The collections NoetherVim ships and curates.
M.CURATED = { "NoetherVim-tex", "NoetherVim-tex/*" }

--- The snipdex this file is written against (:help snipdex.api).
M.API = 1

--- Whether the installed snipdex is older than that.
---@return boolean
function M.outdated() return (require("snipdex").api or 0) < M.API end

--- `<LocalLeader>` as you would press it.
local function localleader()
  return vim.fn.keytrans(vim.g.maplocalleader or "\\")
end

--- SearchLeader as you would press it.
local function searchleader()
  local ok, util = pcall(require, "noethervim.util")
  local key = ok and util.search_leader or "<Space>s"
  return vim.fn.keytrans(vim.api.nvim_replace_termcodes(key, true, true, true))
end

--- NoetherVim's default records (§15.3), from the catalog snipdex passes.
---@param catalog table[] snipdex's collections
---@param host table config.get().snippets, or {}
---@return table[]
function M.defaults(catalog, host)
  local third = type(host) == "table" and type(host.third_party) == "table" and host.third_party or {}
  local out = {}
  if third.autosnippets ~= true then
    out[#out + 1] = { tier = "plugin", kind = "auto", state = "off" }
  end
  if third.on_curated_filetypes ~= true then
    local fts = {}
    for _, c in ipairs(catalog) do
      if c.id == "NoetherVim-tex" or c.id:match("^NoetherVim%-tex/") then
        for _, f in pairs(c.files or {}) do
          for _, ft in ipairs(f.fts or {}) do
            if ft ~= "all" then fts[ft] = true end
          end
        end
      end
    end
    local list = vim.tbl_keys(fts)
    table.sort(list)
    for _, ft in ipairs(list) do out[#out + 1] = { tier = "plugin", ft = ft, state = "off" } end
  end
  return out
end

-- ── Notices ───────────────────────────────────────────────────────────

local function names(items, field)
  local out = {}
  for _, it in ipairs(items or {}) do
    local v = type(it) == "table" and (it[field] or it.collection or it.name) or it
    out[#out + 1] = tostring(v)
  end
  return table.concat(out, ", ")
end

--- snipdex's notices, in NoetherVim's words, naming NoetherVim's keys
--- (§14: snipdex says what happened once; the host says it its way).
---@param data table the SnipdexNotice event's data
function M.notice(data)
  local kind = data.kind
  local picker = searchleader() .. "cs"
  local warn, info = vim.log.levels.WARN, vim.log.levels.INFO
  if kind == "new_collection_off" then
    local lines = { "Snippet collections held back by NoetherVim's defaults:" }
    for _, it in ipairs(data.items or {}) do
      local parts = {}
      if it.off_in and #it.off_in > 0 then parts[#parts + 1] = "off in " .. table.concat(it.off_in, ", ") end
      if it.autosnippets_held then parts[#parts + 1] = "autosnippets held back" end
      lines[#lines + 1] = ("  %s: %s"):format(it.id, table.concat(parts, "; "))
    end
    lines[#lines + 1] = ("To change one: %s, then <A-c>."):format(picker)
    vim.notify(table.concat(lines, "\n"), info)
  elseif kind == "expired" then
    vim.notify(("%d snippet cop%s out of date: the original changed since you copied it.\n%s, then <A-o>.")
      :format(data.count or #(data.items or {}), (data.count or 0) == 1 and "y is" or "ies are", picker), warn)
  elseif kind == "orphaned" and data.records then
    local items = data.items or {}
    local lines = { (#items == 1 and "A snippet choice of yours names something no longer there:"
      or ("%d snippet choices of yours name something no longer there:"):format(#items)) }
    for _, o in ipairs(items) do
      local r = o.record or {}
      lines[#lines + 1] = ("  %s (%s; snippet-policy.json line %s)"):format(
        table.concat(vim.tbl_filter(function(x) return x ~= nil end, { r.collection or r.tier, r.file, r.name or r.trigger }), " "),
        o.why or "gone", tostring(o.line or "?"))
    end
    lines[#lines + 1] = (#items == 1 and "It is kept, in case it comes back. To delete it: %s, then <A-c>, then <A-d> on it."
      or "They are kept, in case they come back. To delete one: %s, then <A-c>, then <A-d> on it."):format(picker)
    vim.notify(table.concat(lines, "\n"), info)
  elseif kind == "orphaned" then
    vim.notify(("A snippet you copied is gone from its plugin; your copy still works.\n%s, then <A-a> on it to unlink.")
      :format(picker), warn)
  elseif kind == "refused" and data.reason == "load_error" then
    vim.notify(("%s could not be loaded; its snippets are missing and the rest still work:\n%s")
      :format(vim.fn.fnamemodify(data.path or "?", ":~"), data.msg or ""), warn)
  elseif kind == "damaged" then
    local where = data.line and (" at line %d, column %d"):format(data.line, data.col or 0) or ""
    local what = data.newer and "was written by a newer version of NoetherVim's snippet manager"
      or data.conflict and ("holds merge-conflict markers" .. where)
      or ("cannot be read" .. where .. (data.msg and (": " .. data.msg) or ""))
    vim.notify(("%s %s.\nYour last good choices apply meanwhile; snippet switches are refused until it is fixed.")
      :format(vim.fn.fnamemodify(data.path or "snippet-policy.json", ":~"), what), warn)
  elseif kind == "not_writable" then
    vim.notify(("Snippet choices cannot be saved: %s."):format(data.msg or "the config directory is read-only"), warn)
  elseif kind == "converted" then
    local r = data.report or {}
    local lines = { ("Your snippet choices moved to snippet-policy.json: %d converted."):format(#(r.converted or {})) }
    local listed = {}
    for _, class in ipairs({ "unresolved", "ambiguous", "unreliable", "unnamed" }) do
      if r[class] and #r[class] > 0 then listed[#listed + 1] = ("%d %s"):format(#r[class], class) end
    end
    if #listed > 0 then lines[#lines + 1] = "Not converted: " .. table.concat(listed, ", ") .. " (:checkhealth noethervim)." end
    if r.pending and #r.pending > 0 then
      lines[#lines + 1] = ("%d wait for a plugin not installed here."):format(#r.pending)
    end
    -- Which old inputs can go: the ones something was converted from.
    local from = {}
    for _, c in ipairs(r.converted or {}) do from[c.source or "?"] = true end
    if from.config then lines[#lines + 1] = "snippets_disabled in config.lua can now be deleted." end
    if from.tex then
      lines[#lines + 1] = "NoetherVim-tex's `snippets` option (conventions, acronyms) can now be deleted."
    end
    vim.notify(table.concat(lines, "\n"), info)
  elseif kind == "deprecated" then
    vim.notify(("%s is no longer read: your choices live in snippet-policy.json now. It can be deleted.")
      :format(data.what or "snippets_disabled"), info)
  elseif kind == "stood_down" then
    vim.notify(("NoetherVim's snippet manager is off: %s.\nWhat you switched off as a whole stays off; every other snippet loads, and none can be switched.\n:checkhealth noethervim says more.")
      :format(data.reason or "?"), warn)
  end
end

-- ── Snippet files ─────────────────────────────────────────────────────

--- The once-ever explanation for an installed plugin's snippet file.
---@param collection string
local function explain(collection)
  local notice = require("noethervim.util.notice")
  if notice.seen("snippets.read-only") then return end
  notice.mark("snippets.read-only")
  local ll = localleader()
  local lines = notice.wrap(("These snippets come with %s, which lazy.nvim manages. "
    .. "This copy is read-only: a change here would be lost at the next "
    .. ":Lazy update."):format(collection:match("^[^/]+")), 58)
  vim.list_extend(lines, {
    "",
    ("  Change a snippet      %sce on it: copies it into your own"):format(ll),
    "                        file, in place of this one",
    ("  Switch one off        %scs, then <C-x> on it"):format(ll),
    "",
  })
  local width = 58
  for _, line in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(line)) end
  local left, right = "<Esc>  close", "This shows once."
  lines[#lines + 1] = left .. string.rep(" ", math.max(2, width - #left - #right)) .. right
  notice.float({ lines = lines, width = width })
end

--- The row of the snippet under the cursor in a snippet file, or nil.
---@param path string
---@param row integer 1-based cursor line
local function row_at(path, row)
  local sd = require("snipdex")
  local _, collection, file = sd.access(path)
  if not collection then return nil end
  local best
  for _, r in ipairs(M.file_rows(collection, file)) do
    local line = r.source and r.source.line
    if line and line <= row and (not best or line > best.source.line) then best = r end
  end
  return best
end

--- Rows of one file, each evaluated as its own filetype (§15.4 file mode).
---@param collection string
---@param file string
---@return table[]
function M.file_rows(collection, file)
  local sd = require("snipdex")
  local out, fts = {}, {}
  for _, f in ipairs(sd.collections()) do
    if f.id == collection then
      for _, x in ipairs(f.fts or {}) do fts[#fts + 1] = x.ft end
    end
  end
  -- A file serving `all` too.
  fts[#fts + 1] = "all"
  local seen = {}
  for _, ft in ipairs(fts) do
    for _, r in ipairs(sd.snippets({ ft = ft }, { collection = collection, file = file, ft = ft })) do
      local key = vim.inspect(r.id) .. ft
      if not seen[key] then
        seen[key] = true
        r.ctx = { ft = ft }
        out[#out + 1] = r
      end
    end
  end
  return out
end

--- What a snippet file's buffer gets (§13, SnipdexFile): the picker for
--- this file, a copy key in a plugin's file, and the once-only notice over
--- an installed plugin's.
---@param data { buf: integer, access: string, collection: string?, file: string? }
function M.on_file(data)
  local buf = data.buf
  if not vim.api.nvim_buf_is_valid(buf) or vim.b[buf].noethervim_snippet_file then return end
  vim.b[buf].noethervim_snippet_file = data.access
  local path = vim.api.nvim_buf_get_name(buf)
  vim.keymap.set("n", "<LocalLeader>cs", function()
    require("noethervim.inspect").snippets({ file = path, line = vim.api.nvim_win_get_cursor(0)[1] })
  end, { buf = buf, desc = "snippet picker for this file" })
  if data.access ~= "yours" then
    vim.keymap.set("n", "<LocalLeader>ce", function()
      local r = row_at(path, vim.api.nvim_win_get_cursor(0)[1])
      if not r then return vim.notify("NoetherVim: no loaded snippet comes from this spot", vim.log.levels.WARN) end
      M.edit(r)
    end, { buf = buf, desc = "copy this snippet into your own file" })
  end
  if data.access == "installed" and data.collection then
    local function ready()
      if vim.api.nvim_get_current_buf() ~= buf or vim.fn.mode() ~= "n" then return false end
      explain(data.collection)
      return true
    end
    vim.schedule(function()
      if ready() or not vim.api.nvim_buf_is_valid(buf) then return end
      vim.api.nvim_create_autocmd("BufEnter", { buffer = buf, once = true, callback = function() vim.schedule(ready) end })
    end)
  end
end

--- Open a file at a line.
---@param path string
---@param line? integer
function M.open(path, line)
  if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= vim.fs.normalize(path) then
    vim.cmd.edit(vim.fn.fnameescape(path))
  end
  if line and line > 0 then
    pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
    vim.cmd("normal! zzzv")
  end
end

--- "Edit this snippet" (<C-e>, <LocalLeader>ce): yours opens; a foreign
--- snippet is copied into your root, or its existing copy opens (§12.1).
---@param row table a snipdex row
function M.edit(row)
  local sd = require("snipdex")
  if row.tier == "user" or row.unnamed then
    if row.source and row.source.file then return M.open(row.source.file, row.source.line) end
    return
  end
  local r = sd.copy(row.id, { ft = row.ft })
  if r.refused then
    local why = ({
      no_user = "your config is off (NOETHERVIM_NO_USER), so there is nowhere to copy it",
      runtime = "it is added by code, so there is no source to copy",
      no_literal_call = "it is built by code (a loop or helper), so it cannot be copied on its own",
      unnamed = "it has no stable name: " .. tostring(r.cause),
    })[r.refused] or r.refused
    vim.notify("NoetherVim: not copied: " .. why .. ".", vim.log.levels.WARN)
    if row.source and row.source.file then M.open(row.source.file, row.source.line) end
    return
  end
  M.open(r.path, r.line)
  if r.existing then
    vim.notify("NoetherVim: you already copied this snippet; this is your copy.")
  elseif r.pending then
    vim.notify("NoetherVim: this snippet is already copied here. Save the file to use it.")
  else
    vim.notify("NoetherVim: copied. Save to use your copy; the original is replaced while it loads. `u` takes it back.")
  end
end

-- ── The converter's inputs (§17) ──────────────────────────────────────

--- NoetherVim-tex's `snippets` options from its lazy spec, without loading
--- it: read through lazy's resolved opts, so the latex bundle's module is
--- never named.
---@return table?
local function tex_options()
  local ok, lazy_config = pcall(require, "lazy.core.config")
  local plugin = ok and lazy_config.plugins["NoetherVim-tex"]
  if not plugin then return nil end
  local okv, opts = pcall(function() return require("lazy.core.plugin").values(plugin, "opts", false) end)
  return okv and type(opts) == "table" and type(opts.snippets) == "table" and opts.snippets or nil
end

--- Run the converter once the first loads are in (§17). Never under
--- NOETHERVIM_NO_USER: there is no policy file then, and snipdex refuses.
function M.migrate()
  local config = require("noethervim.config")
  if not config.user_dir() then return end
  local sd = require("snipdex")
  local disabled = config.get().snippets_disabled
  local report = sd.migrate({
    toggles = vim.fs.joinpath(vim.fn.stdpath("state"), "noethervim", "snippet-toggles.json"),
    disabled = type(disabled) == "table" and disabled or nil,
    tex = tex_options(),
    config_dir = config.user_dir(),
  })
  -- Inputs already converted elsewhere (a second machine): say they can
  -- go. Only when the converter wrote nothing: its summary is otherwise
  -- the one migration notice (§14).
  if not report.written then
    local by = report.already_by or {}
    if (by.config or 0) > 0 and type(disabled) == "table" and #disabled > 0 then
      M.notice({ kind = "deprecated", what = "snippets_disabled in config.lua" })
    end
    if (by.tex or 0) > 0 then
      M.notice({ kind = "deprecated", what = "NoetherVim-tex's `snippets` option (conventions, acronyms)" })
    end
  end
end

-- ── The completion menu (§11.1, G17) ──────────────────────────────────

--- blink's transform_items: drop items whose trigger is a pattern (their
--- insertText would paste the pattern) and items snipdex does not show, so
--- an off snippet can never be accepted from the menu.
---@param items table[]
---@return table[]
function M.filter(items)
  local ok, sd = pcall(require, "snipdex")
  if not ok or not sd.active() then return items end
  -- All items judged in one context: the menu asks for every item at once,
  -- and working out the context is most of the cost of one judgement.
  local ids, at = {}, {}
  for i, item in ipairs(items) do
    local id = item.data and item.data.snip_id
    if id then
      ids[#ids + 1] = id
      at[i] = #ids
    end
  end
  local visible = sd.visible_ids(ids)
  local out = {}
  for i, item in ipairs(items) do
    local k = at[i]
    if not k or (visible[k] and not sd.is_pattern(ids[k])) then out[#out + 1] = item end
  end
  return out
end

-- ── Setup ─────────────────────────────────────────────────────────────

--- At startup: snipdex set up (cheap: options and autocommands), and the
--- notice and snippet-file handlers registered.
function M.setup()
  local ok, sd = pcall(require, "snipdex")
  if not ok then return end
  if M.outdated() then
    vim.notify("The installed snipdex.nvim, which manages your snippets, is older than this NoetherVim needs.\n"
      .. "Run :Lazy update snipdex.nvim and restart.", vim.log.levels.WARN)
  end
  local config = require("noethervim.config")
  local dir = config.user_dir()
  sd.setup({
    user_root = dir and (dir .. "/LuaSnip") or false,
    policy_file = dir and (dir .. "/snippet-policy.json") or false,
    host_config = function()
      local s = config.get().snippets
      return type(s) == "table" and s or {}
    end,
    host_defaults = M.defaults,
    curated = M.CURATED,
  })
  local group = vim.api.nvim_create_augroup("noethervim.snippets", { clear = true })
  vim.api.nvim_create_autocmd("User", { group = group, pattern = "SnipdexNotice",
    desc = "noethervim: snipdex's notices, in NoetherVim's words",
    callback = function(ev) pcall(M.notice, ev.data or {}) end })
  vim.api.nvim_create_autocmd("User", { group = group, pattern = "SnipdexFile",
    desc = "noethervim: a snippet file's keys and its once-only notice",
    callback = function(ev) pcall(M.on_file, ev.data or {}) end })
end

--- From LuaSnip's config, after ls.setup(): attach, then convert.
function M.attach()
  local ok, sd = pcall(require, "snipdex")
  if not ok then return end
  sd.attach()
  vim.schedule(function() pcall(M.migrate) end)
end

return M
