--- :NoetherVim snippets: every loaded snippet, what it is doing, and why
--- (docs/design/snippets.md §15.4). snipdex decides; this picker shows it
--- and sends the keys back to it.
---
--- ROWS
--- One row per (snippet, filetype). A row whose filetype is one of the
--- origin buffer's, or `all`, is judged in the origin window, as Tab there
--- would judge it; any other row is judged as its own filetype. The state
--- column is what Tab and the menu do (on, off, hidden, shadowed,
--- replaced); the reason column says who decided, at what level and for
--- which filetype (`you·tex`: your choice, for tex).
---
--- A SWITCH REACHES AS FAR AS THE REASON IT OVERRIDES
--- <C-x> on a row reading `default·tex` switches it for tex only; on a row
--- with no filetype in its reason, everywhere. Every switch says how far it
--- reached, and names any narrower choice of yours it left alone.
---@diagnostic disable: undefined-doc-name

local Snacks = require("snacks")
local ui = require("noethervim.inspect.ui")
local hint_footer = ui.hint_footer

local M = {}

local STATE_HL = {
  on = "DiagnosticOk", off = "DiagnosticWarn", hidden = "Comment",
  shadowed = "Comment", replaced = "DiagnosticInfo",
}

local function sd() return require("snipdex") end
local function host() return require("noethervim.snippets.host") end

--- What a row says when its label would be a pattern: a pattern names
--- nothing a reader recognises, the snippet's own name does.
local function label_of(r)
  if r.pattern then
    return (r.name and r.name ~= "" and r.name) or (r.desc and r.desc ~= "" and r.desc) or r.triggers[1]
  end
  return table.concat(r.triggers, "/")
end

--- The reason column, with its notes: shadowed by whom, may lose to whom.
local function reason_of(r)
  local parts = {}
  if r.reason then parts[#parts + 1] = r.reason end
  if r.shadowed_by then
    parts[#parts + 1] = "by " .. (r.shadowed_by.trigger or "?") .. " (" .. (r.shadowed_by.collection or "?") .. ")"
  end
  if r.may_lose_to then parts[#parts + 1] = "may lose" end
  -- A multi-prefix entry stays on while one alias is offered; the aliases
  -- shadowed on their own are named here (§10.2).
  for _, a in ipairs(r.shadowed_aliases or {}) do
    parts[#parts + 1] = a.trigger .. " shadowed by " .. (a.by.collection or "?")
  end
  return table.concat(parts, ", ")
end

--- Every row to show: per loaded filetype, judged in the origin window
--- when the filetype is the origin's or `all`, else as its own.
---@param origin integer window
---@param opts table
---@return table[] rows, string[] F
local function rows_for(origin, opts)
  local F = sd().filetypes({ win = origin })
  local Fset = {}
  for _, ft in ipairs(F) do Fset[ft] = true end
  local rows = {}
  if opts.file then
    local _, collection, file = sd().access(opts.file)
    if not collection then return {}, F end
    -- Loads its filetypes and, for a held-back collection, the collection.
    for _, c in ipairs(sd().collections()) do
      if c.id == collection then
        for _, x in ipairs(c.fts or {}) do sd().load(collection, x.ft) end
      end
    end
    rows = host().file_rows(collection, file)
    table.sort(rows, function(a, b)
      local la, lb = a.source and a.source.line or 0, b.source and b.source.line or 0
      if la ~= lb then return la < lb end
      return a.ft < b.ft
    end)
    return rows, F
  end
  local fts = {}
  local ok, ls = pcall(require, "luasnip")
  if ok then
    for _, kind in ipairs({ "snippets", "autosnippets" }) do
      for ft in pairs(ls.get_snippets(nil, { type = kind }) or {}) do fts[ft] = true end
    end
  end
  for ft in pairs(fts) do
    local ctx = (Fset[ft] or ft == "all") and { win = origin } or { ft = ft }
    local filter = { ft = ft, collection = opts.collection }
    for _, r in ipairs(sd().snippets(ctx, filter)) do
      r.ft, r.ctx = ft, ctx
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, function(a, b)
    if a.ft ~= b.ft then return a.ft < b.ft end
    if (a.pattern or false) ~= (b.pattern or false) then return not a.pattern end
    return label_of(a):lower() < label_of(b):lower()
  end)
  return rows, F
end

--- Rows a choice of yours decided, and replaced, expired, orphaned or
--- may-lose rows (<A-o>).
local function changed(r)
  if r.winner and r.winner.layer == 3 then return true end
  if r.state == "replaced" or r.may_lose_to then return true end
  return r.copy and (r.copy.status == "expired" or r.copy.status == "orphaned") or false
end

local function to_items(rows, only_changed)
  local items = {}
  for _, r in ipairs(rows) do
    if not only_changed or changed(r) then
      items[#items + 1] = {
        row = r,
        text = table.concat({ r.ft, label_of(r), table.concat(r.triggers, " "), r.desc or "",
          r.collection or "", r.id.file or "", r.state or "", r.reason or "" }, " "),
        file = r.source and r.source.file or nil,
        pos = r.source and r.source.line and { r.source.line, 0 } or nil,
      }
    end
  end
  return items
end

--- Say what a set of results did (§9.3 step 8): reach in words, what was
--- already so, what stays different, and why anything was refused.
---@param res table C.set's result
local function report(res)
  local warn = vim.log.levels.WARN
  if res.refused then
    local why = ({
      no_file = "your config is off (NOETHERVIM_NO_USER), so there is no file to remember it in",
      not_writable = "the config directory is read-only",
      damaged = "snippet-policy.json is damaged; fix it first",
      newer = "snippet-policy.json was written by a newer NoetherVim",
      unreadable = "snippet-policy.json cannot be read",
    })[res.refused] or res.refused
    if res.detail and res.detail.line then why = why .. (" (line %d)"):format(res.detail.line) end
    return vim.notify("NoetherVim: nothing switched: " .. why .. ".", warn)
  end
  local lines, level = {}, vim.log.levels.INFO
  for _, r in ipairs(res.results or {}) do
    if r.refused == "unnamed" then
      lines[#lines + 1] = ("Not switched: it has no stable name (%s). Switch its %s instead (<A-x>, or <A-c>).")
        :format(r.cause or "?", r.alternative and r.alternative.file and "file" or "collection")
      level = warn
    elseif r.refused == "not_here" then
      lines[#lines + 1] = "Not switched: it does not apply here."
      level = warn
    elseif r.refused then
      lines[#lines + 1] = "Not switched: " .. tostring(r.refused)
      level = warn
    elseif r.already then
      local why = r.hidden and "; its author keeps it out of the menu" or ""
      lines[#lines + 1] = ("Already %s here%s."):format(r.already, why)
    elseif r.reach and r.reach.text then
      lines[#lines + 1] = "Switched " .. r.reach.text .. "."
    end
    for _, d in ipairs(r.still_differs or {}) do
      lines[#lines + 1] = ("  still %s%s: your choice there (%s)"):format(d.state,
        d.ft and (" in " .. d.ft) or "", d.name or d.file or d.collection)
    end
  end
  if #lines > 0 then vim.notify(table.concat(lines, "\n"), level) end
end

--- Ask for one filetype, then run `fn(ft)`.
local function choose_ft(fts, prompt, fn)
  if #fts == 1 then return fn(fts[1]) end
  vim.ui.select(fts, { prompt = prompt }, function(ft) if ft then fn(ft) end end)
end

--- Rebuild a picker's items in place. The cursor stays on the row it was
--- on (the rows keep their order; only what they say changes), and the
--- selection, which the action just used, is cleared, as snacks' own
--- refresh does.
local function reload(picker, items)
  picker.opts.items = items
  picker.list:set_selected()
  picker.list:set_target()
  picker:find({ refresh = true })
end

local function refresh(picker, origin, opts)
  reload(picker, to_items(rows_for(origin, opts), opts.only_changed))
end

--- The snippet list.
---@param opts? { file?: string, line?: integer, collection?: string, only_changed?: boolean, origin?: integer }
function M.snippets(opts)
  opts = type(opts) == "table" and opts or {}
  local ok_sd = pcall(require, "snipdex")
  if not ok_sd or not package.loaded["luasnip"] then
    -- Snippets load on the first InsertEnter; the picker loads them itself.
    pcall(require, "luasnip")
  end
  if not ok_sd or not sd().active() then
    return vim.notify("NoetherVim: the snippet manager (snipdex) is not available", vim.log.levels.WARN)
  end
  sd().reread()
  local origin = opts.origin or vim.api.nvim_get_current_win()
  opts.origin = origin
  local rows, F = rows_for(origin, opts)
  if #rows == 0 then
    return vim.notify(opts.file and "NoetherVim: no loaded snippets come from this file"
      or "NoetherVim: no snippets are loaded", vim.log.levels.WARN)
  end
  local items = to_items(rows, opts.only_changed)

  local title = ("NoetherVim Snippets (%s)"):format(#F > 0 and table.concat(F, ", ") or "no filetype")
  if opts.file then title = "NoetherVim Snippets: " .. vim.fn.fnamemodify(opts.file, ":t") end
  if opts.collection then title = "NoetherVim Snippets: " .. opts.collection end
  if opts.only_changed then title = title .. " (changed)" end

  local function selected(picker)
    return vim.tbl_map(function(it) return it.row end, picker:selected({ fallback = true }))
  end
  local function switch(picker, want)
    local list = vim.tbl_map(function(r)
      if r.unnamed then return { selector = { collection = r.collection, file = r.id.file, unnamed = r.unnamed }, ctx = r.ctx } end
      return { selector = r.id, ctx = r.ctx }
    end, selected(picker))
    report(sd().set(list, want))
    refresh(picker, origin, opts)
  end
  local function switch_files(picker, want)
    local list, seen = {}, {}
    for _, r in ipairs(selected(picker)) do
      if r.id.file then
        local key = r.collection .. "\0" .. r.id.file .. "\0" .. r.ft
        if not seen[key] then
          seen[key] = true
          list[#list + 1] = { selector = { collection = r.collection, file = r.id.file }, ctx = r.ctx }
        end
      end
    end
    if #list == 0 then return vim.notify("NoetherVim: added by code, so there is no file to switch", vim.log.levels.WARN) end
    report(sd().set(list, want))
    refresh(picker, origin, opts)
  end
  local function copy_row(picker)
    local it = picker:current()
    return it and it.row
  end

  Snacks.picker({
    title = title,
    items = items,
    preview = "file",
    confirm = function(picker, item)
      picker:close()
      if item and item.file then host().open(item.file, item.pos and item.pos[1]) end
    end,
    on_show = function(picker)
      if not (opts.file and opts.line) then return end
      local best
      for i, item in ipairs(items) do
        if item.pos and item.pos[1] <= opts.line then best = i end
      end
      if best then picker.list:view(best) end
    end,
    format = function(item)
      local r = item.row
      local ret = {} ---@type snacks.picker.Highlight[]
      ret[#ret + 1] = { ("%-9s"):format(r.state or "?"), STATE_HL[r.state] or "Normal" }
      local reason = reason_of(r)
      if #reason > 18 then reason = reason:sub(1, 17) .. "…" end
      ret[#ret + 1] = { ("%-19s"):format(reason), "Comment" }
      ret[#ret + 1] = { ("%-10s"):format(r.ft), "SnacksPickerLabel" }
      local label = label_of(r)
      if vim.fn.strdisplaywidth(label) > 22 then label = vim.fn.strcharpart(label, 0, 21) .. "…" end
      ret[#ret + 1] = { label .. string.rep(" ", math.max(1, 23 - vim.fn.strdisplaywidth(label))), r.pattern and "Special" or nil }
      ret[#ret + 1] = { r.kind == "autosnippets" and "auto " or "     ", "Comment" }
      if r.desc and r.desc ~= "" then
        ret[#ret + 1] = { r.desc, "Comment" }
      else
        ret[#ret + 1] = { r.id.file or r.collection or "", "NonText" }
      end
      return ret
    end,
    actions = {
      snippet_off = function(picker) switch(picker, "off") end,
      snippet_on = function(picker) switch(picker, "on") end,
      file_off = function(picker) switch_files(picker, "off") end,
      file_on = function(picker) switch_files(picker, "on") end,
      edit_snippet = function(picker)
        local r = copy_row(picker)
        picker:close()
        if r then host().edit(r) end
      end,
      restore = function(picker)
        local r = copy_row(picker)
        if not (r and r.copy) then return vim.notify("NoetherVim: that is not a copy", vim.log.levels.WARN) end
        picker:close()
        local res = sd().restore(r.id)
        if res.refused then return vim.notify("NoetherVim: " .. res.refused, vim.log.levels.WARN) end
        host().open(res.path, res.line)
        vim.notify("NoetherVim: your copy is removed from the buffer. Save to bring the original back; `u` keeps the copy.")
      end,
      diff = function(picker)
        local r = copy_row(picker)
        if not (r and r.copy) then return vim.notify("NoetherVim: that is not a copy", vim.log.levels.WARN) end
        local d = sd().diff(r.id)
        if d.refused then return vim.notify("NoetherVim: no diff: " .. d.refused, vim.log.levels.WARN) end
        picker:close()
        vim.cmd("tabnew")
        local function scratch(lines, name)
          local b = vim.api.nvim_create_buf(false, true)
          vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
          vim.bo[b].filetype = "lua"
          pcall(vim.api.nvim_buf_set_name, b, name)
          return b
        end
        vim.api.nvim_win_set_buf(0, scratch(d.mine, "your copy"))
        vim.cmd("diffthis")
        vim.cmd("vsplit")
        vim.api.nvim_win_set_buf(0, scratch(d.theirs, "the original now"))
        vim.cmd("diffthis")
      end,
      acknowledge = function(picker)
        local r = copy_row(picker)
        if not (r and r.copy) then return vim.notify("NoetherVim: that is not a copy", vim.log.levels.WARN) end
        picker:close()
        local res = sd().acknowledge(r.id)
        if res.refused then return vim.notify("NoetherVim: " .. res.refused, vim.log.levels.WARN) end
        host().open(res.path, res.line)
        vim.notify(res.unlinked and "NoetherVim: unlinked: it is a plain snippet of yours now. Save to keep it."
          or "NoetherVim: the original's current version is recorded. Save to keep it.")
      end,
      only_changed = function(picker)
        picker:close()
        M.snippets(vim.tbl_extend("force", opts, { only_changed = not opts.only_changed }))
      end,
      collections = function(picker)
        picker:close()
        M.collections({ origin = origin })
      end,
    },
    win = {
      input = {
        -- Least important first: a narrow window drops from the front.
        footer = hint_footer({
          { "<a-c>", "collections" }, { "<a-o>", opts.only_changed and "all" or "changed" },
          { "<c-e>", "edit" }, { "<c-x>", "off" }, { "<c-y>", "on" },
        }),
        footer_pos = "center",
        keys = {
          ["<CR>"] = { "confirm", mode = { "i", "n" }, desc = "open the snippet's source" },
          ["<C-x>"] = { "snippet_off", mode = { "i", "n" }, desc = "switch off (as far as its reason reaches)" },
          ["<C-y>"] = { "snippet_on", mode = { "i", "n" }, desc = "switch on (as far as its reason reaches)" },
          ["<A-x>"] = { "file_off", mode = { "i", "n" }, desc = "switch its file off" },
          ["<A-y>"] = { "file_on", mode = { "i", "n" }, desc = "switch its file on" },
          ["<C-e>"] = { "edit_snippet", mode = { "i", "n" }, desc = "edit: yours opens, a plugin's is copied to yours" },
          ["<A-r>"] = { "restore", mode = { "i", "n" }, desc = "restore the original of a copy" },
          ["<A-d>"] = { "diff", mode = { "i", "n" }, desc = "diff a copy against its original now" },
          ["<A-a>"] = { "acknowledge", mode = { "i", "n" }, desc = "acknowledge an expired copy; unlink an orphaned one" },
          ["<A-o>"] = { "only_changed", mode = { "i", "n" }, desc = "only rows a choice of yours or a copy changed" },
          ["<A-c>"] = { "collections", mode = { "i", "n" }, desc = "collections view" },
        },
      },
      list = {
        keys = {
          ["<CR>"] = { "confirm", desc = "open the snippet's source" },
          ["<C-x>"] = { "snippet_off", desc = "switch off (as far as its reason reaches)" },
          ["<C-y>"] = { "snippet_on", desc = "switch on (as far as its reason reaches)" },
          ["<A-x>"] = { "file_off", desc = "switch its file off" },
          ["<A-y>"] = { "file_on", desc = "switch its file on" },
          ["<C-e>"] = { "edit_snippet", desc = "edit: yours opens, a plugin's is copied to yours" },
          ["<A-r>"] = { "restore", desc = "restore the original of a copy" },
          ["<A-d>"] = { "diff", desc = "diff a copy against its original now" },
          ["<A-a>"] = { "acknowledge", desc = "acknowledge an expired copy; unlink an orphaned one" },
          ["<A-o>"] = { "only_changed", desc = "only rows a choice of yours or a copy changed" },
          ["<A-c>"] = { "collections", desc = "collections view" },
        },
      },
    },
  })
end

-- ── The collections view (§15.4) ──────────────────────────────────────

local VALUE_HL = { on = "DiagnosticOk", ["on+auto"] = "DiagnosticOk", off = "DiagnosticWarn", mixed = "DiagnosticHint" }

--- A collection's per-filetype differences from its value here, in words.
local function differences(c)
  local out = {}
  for _, f in ipairs(c.fts or {}) do
    if not c.applies or f.value ~= c.value then
      out[#out + 1] = ("%s in %s"):format(f.value or f.state or "?", f.ft)
    end
  end
  return table.concat(out, " · ")
end

--- What the collections view's preview says about a collection.
---@param c table a snipdex collection row
---@return string
local function describe(c)
  local lines = { "# " .. c.id }
  if c.label and c.label ~= "" then lines[#lines + 1] = c.label end
  lines[#lines + 1] = ""
  lines[#lines + 1] = ("- tier: %s%s"):format(c.tier or "?", c.plugin and ("; from " .. c.plugin) or "")
  lines[#lines + 1] = ("- by default: %s"):format(c.default or "on")
  lines[#lines + 1] = ("- here: %s%s"):format(c.applies and (c.value or "?") or "does not apply",
    c.reason and (" (" .. c.reason .. ")") or "")
  if c.has_auto then
    lines[#lines + 1] = ("- autosnippets: %s"):format(c.gate == "on" and "fire as you type" or "held back")
  end
  lines[#lines + 1] = ("- loaded: %s"):format(c.loaded and "yes" or "not yet (<CR> loads it to preview)")
  if c.fts and #c.fts > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "## By filetype"
    for _, f in ipairs(c.fts) do
      lines[#lines + 1] = ("- %s: %s%s"):format(f.ft, f.value or f.state or "?", f.reason and (" (" .. f.reason .. ")") or "")
    end
  end
  return table.concat(lines, "\n")
end

local function collection_items(origin)
  local items = {}
  for _, c in ipairs(sd().collections({ win = origin })) do
    items[#items + 1] = { c = c, text = table.concat({ c.id, c.tier, c.label or "", c.value or "" }, " "),
      preview = { text = describe(c), ft = "markdown", loc = false } }
  end
  for _, o in ipairs(sd().records().orphaned or {}) do
    local r = o.record
    items[#items + 1] = { orphan = o, text = "orphaned " .. (r.collection or r.tier or "") .. " " .. (r.file or "") .. " " .. (r.name or ""),
      preview = { text = table.concat({ "# An orphaned choice", "",
        ("snippet-policy.json, line %s: %s"):format(tostring(o.line), o.why or "gone"), "",
        "```json", vim.json.encode(r), "```", "", "It is kept in case it comes back; <A-d> deletes it." }, "\n"),
        ft = "markdown", loc = false } }
  end
  return items
end

--- The collections view: one row per collection, its value here
--- (off · on · on+auto), why, and where it differs by filetype.
---@param opts? { origin?: integer }
function M.collections(opts)
  opts = opts or {}
  local origin = opts.origin or vim.api.nvim_get_current_win()
  local F = sd().filetypes({ win = origin })

  local function rerun(picker) reload(picker, collection_items(origin)) end
  -- A collection that does not apply here asks which filetype first.
  local function set(picker, c, steps)
    local function run(ft)
      local list = {}
      for _, st in ipairs(steps) do
        local sel = { collection = c.id, kind = st.auto and "auto" or nil, ft = ft }
        local res = sd().set({ { selector = sel, ctx = ft and { ft = ft } or { win = origin } } }, st.want)
        report(res)
        list[#list + 1] = res
      end
      rerun(picker)
    end
    if c.applies then return run(nil) end
    local fts = vim.tbl_map(function(f) return f.ft end, c.fts or {})
    if #fts == 0 then return vim.notify("NoetherVim: that collection serves no filetype yet", vim.log.levels.WARN) end
    choose_ft(fts, ("%s: for which filetype?"):format(c.id), run)
  end
  local function current(picker)
    local it = picker:current()
    return it and it.c, it and it.orphan
  end
  -- Whether every snippet of `c` is an autosnippet. `on` (autosnippets
  -- held back) would switch on nothing there, so such a collection is
  -- offered off and on+auto only. Known once it has loaded: load it, as
  -- <CR> does to preview, and look again.
  local function only_auto(c)
    if not c.loaded then
      for _, f in ipairs(c.fts or {}) do sd().load(c.id, f.ft) end
      for _, x in ipairs(sd().collections({ win = origin })) do
        if x.id == c.id then return x.only_auto == true end
      end
    end
    return c.only_auto == true
  end

  Snacks.picker({
    title = ("NoetherVim Snippet Collections (%s)"):format(#F > 0 and table.concat(F, ", ") or "no filetype"),
    items = collection_items(origin),
    preview = "preview",
    format = function(item)
      if item.orphan then
        local r = item.orphan.record
        return {
          { "orphaned  ", "DiagnosticWarn" },
          { ("%-34s"):format(table.concat(vim.tbl_filter(function(x) return x ~= nil end,
            { r.collection or r.tier, r.file, r.name or r.trigger }), " ")) },
          { ("%s, line %s"):format(item.orphan.why or "gone", tostring(item.orphan.line)), "Comment" },
        }
      end
      local c = item.c
      local value = c.applies and (c.value or "?") or "n/a"
      local ret = {} ---@type snacks.picker.Highlight[]
      ret[#ret + 1] = { ("%-9s"):format(value), VALUE_HL[value] or "Comment" }
      ret[#ret + 1] = { ("%-14s"):format(c.reason or (c.value == "on" and c.gate_reason == "default" and "held" or "")), "Comment" }
      ret[#ret + 1] = { ("%-30s"):format(c.id), "SnacksPickerLabel" }
      ret[#ret + 1] = { ("%-8s"):format(c.tier), "Comment" }
      ret[#ret + 1] = { c.loaded and "loaded  " or "        ", "NonText" }
      ret[#ret + 1] = { differences(c), "Comment" }
      return ret
    end,
    confirm = function(picker, item)
      if not (item and item.c) then return end
      picker:close()
      for _, f in ipairs(item.c.fts or {}) do sd().load(item.c.id, f.ft) end
      M.snippets({ collection = item.c.id, origin = origin })
    end,
    actions = {
      coll_off = function(picker)
        local c = current(picker)
        if c then set(picker, c, { { want = "off" } }) end
      end,
      coll_on = function(picker)
        local c = current(picker)
        if not c then return end
        if only_auto(c) then return set(picker, c, { { want = "on" }, { want = "on", auto = true } }) end
        set(picker, c, { { want = "on" } })
      end,
      coll_auto = function(picker)
        local c = current(picker)
        if not c then return end
        if only_auto(c) then
          -- Between off and on+auto: there is no `on` worth stopping at.
          if c.value == "on+auto" then return set(picker, c, { { want = "off" } }) end
          return set(picker, c, { { want = "on" }, { want = "on", auto = true } })
        end
        if c.value == "on+auto" then
          set(picker, c, { { want = "off", auto = true } })
        elseif c.value == "on" then
          set(picker, c, { { want = "on", auto = true } })
        else
          set(picker, c, { { want = "on" }, { want = "on", auto = true } })
        end
      end,
      coll_for_ft = function(picker)
        local c = current(picker)
        if not c then return end
        -- The collection's filetypes, the origin's first; never `all`,
        -- which is not a filetype a choice can be made for (§15.4).
        local fts = {}
        for _, ft in ipairs(F) do
          if ft ~= "all" and vim.iter(c.fts or {}):any(function(f) return f.ft == ft end) then fts[#fts + 1] = ft end
        end
        for _, f in ipairs(c.fts or {}) do
          if f.ft ~= "all" and not vim.tbl_contains(fts, f.ft) then fts[#fts + 1] = f.ft end
        end
        if #fts == 0 then return vim.notify("NoetherVim: that collection serves no filetype but `all`", vim.log.levels.WARN) end
        local values = only_auto(c) and { "off", "on+auto" } or { "off", "on", "on+auto" }
        choose_ft(fts, ("%s: for which filetype?"):format(c.id), function(ft)
          vim.ui.select(values, { prompt = ("%s in %s:"):format(c.id, ft) }, function(v)
            if not v then return end
            local steps = v == "off" and { { want = "off" } }
              or v == "on" and { { want = "on" }, { want = "off", auto = true } }
              or { { want = "on" }, { want = "on", auto = true } }
            for _, st in ipairs(steps) do
              report(sd().set({ { selector = { collection = c.id, kind = st.auto and "auto" or nil, ft = ft },
                ctx = { ft = ft } } }, st.want))
            end
            rerun(picker)
          end)
        end)
      end,
      forget = function(picker)
        local _, orphan = current(picker)
        if not orphan then return vim.notify("NoetherVim: <A-d> deletes an orphaned choice", vim.log.levels.WARN) end
        local res = sd().forget(orphan.record)
        if res.refused then report(res) else vim.notify("NoetherVim: that choice is deleted.") end
        rerun(picker)
      end,
    },
    win = {
      input = {
        footer = hint_footer({
          { "<cr>", "snippets" }, { "<a-f>", "one filetype" }, { "<c-a>", "autosnippets" },
          { "<c-x>", "off" }, { "<c-y>", "on" },
        }),
        footer_pos = "center",
        keys = {
          ["<CR>"] = { "confirm", mode = { "i", "n" }, desc = "its snippets (loading it to preview)" },
          ["<C-x>"] = { "coll_off", mode = { "i", "n" }, desc = "collection off" },
          ["<C-y>"] = { "coll_on", mode = { "i", "n" }, desc = "collection on (autosnippets untouched)" },
          ["<C-a>"] = { "coll_auto", mode = { "i", "n" }, desc = "step on <-> on+auto (off goes to on+auto; all-autosnippet collections: off <-> on+auto)" },
          ["<A-f>"] = { "coll_for_ft", mode = { "i", "n" }, desc = "off / on / on+auto for one filetype" },
          ["<A-d>"] = { "forget", mode = { "i", "n" }, desc = "delete an orphaned choice" },
        },
      },
      list = {
        keys = {
          ["<CR>"] = { "confirm", desc = "its snippets (loading it to preview)" },
          ["<C-x>"] = { "coll_off", desc = "collection off" },
          ["<C-y>"] = { "coll_on", desc = "collection on (autosnippets untouched)" },
          ["<C-a>"] = { "coll_auto", desc = "step on <-> on+auto (off goes to on+auto; all-autosnippet collections: off <-> on+auto)" },
          ["<A-f>"] = { "coll_for_ft", desc = "off / on / on+auto for one filetype" },
          ["<A-d>"] = { "forget", desc = "delete an orphaned choice" },
        },
      },
    },
  })
end

return M
