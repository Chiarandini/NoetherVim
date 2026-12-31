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
---
--- HERE, THEN ELSEWHERE
--- Rows that apply in the origin buffer (its filetypes and `all`) come
--- first; rows of other filetypes loaded this session follow, their state
--- and filetype dimmed: their state is what they do in their own buffers.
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
    for _, r in ipairs(rows) do r.here = Fset[r.ft] or r.ft == "all" end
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
      r.ft, r.ctx, r.here = ft, ctx, Fset[ft] or ft == "all"
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, function(a, b)
    if a.here ~= b.here then return a.here end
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
      stood_down = "the snippet manager is off this session (:checkhealth noethervim says why)",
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

  local here, elsewhere = 0, 0
  for _, it in ipairs(items) do
    if it.row.here then here = here + 1 else elsewhere = elsewhere + 1 end
  end
  local title = ("Snippets (%s) · %d here"):format(#F > 0 and table.concat(F, ", ") or "no filetype", here)
  if elsewhere > 0 then title = ("%s, %d elsewhere"):format(title, elsewhere) end
  if opts.file then title = "Snippets: " .. vim.fn.fnamemodify(opts.file, ":t") end
  if opts.collection then title = "Snippets: " .. opts.collection end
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
      -- A row of another filetype is dimmed: its state is not what Tab
      -- does here.
      ret[#ret + 1] = { ("%-9s"):format(r.state or "?"), r.here and (STATE_HL[r.state] or "Normal") or "Comment" }
      local reason = reason_of(r)
      if #reason > 18 then reason = reason:sub(1, 17) .. "…" end
      ret[#ret + 1] = { ("%-19s"):format(reason), "Comment" }
      ret[#ret + 1] = { ("%-10s"):format(r.ft), r.here and "SnacksPickerLabel" or "Comment" }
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

--- A row's glyph: on, on with its autosnippets held back, off, or not
--- applying here.
local function glyph(c)
  if not c.applies then return "◌", "NonText" end
  if c.value == "off" then return "○", "DiagnosticWarn" end
  if c.value == "on" and c.has_auto then return "◐", "DiagnosticHint" end
  return "●", "DiagnosticOk"
end

--- Who a collection belongs to, in a word.
local function owner(c)
  if c.tier == "user" then return "yours" end
  if c.tier == "curated" then
    local plugin = c.plugin or c.id:match("^[^/]+")
    for _, pat in ipairs(host().CURATED) do
      if plugin == pat:match("^[^/*]+") then return "NoetherVim" end
    end
    return "promoted"
  end
  return "plugin"
end

--- Collections in a reading order: yours, then NoetherVim's and promoted
--- ones, then plugins'; a manifest's entries right after their plugin's
--- main collection, drawn as its branches.
local function ordered(list)
  local rank = { user = 1, curated = 2, plugin = 3 }
  table.sort(list, function(a, b)
    local ra, rb = rank[a.tier] or 4, rank[b.tier] or 4
    if ra ~= rb then return ra < rb end
    local pa, pb = a.id:match("^[^/]+"), b.id:match("^[^/]+")
    if pa ~= pb then return pa:lower() < pb:lower() end
    -- The main collection before its entries.
    local ma, mb = a.id == pa, b.id == pb
    if ma ~= mb then return ma end
    return a.id < b.id
  end)
  local present = {}
  for _, c in ipairs(list) do present[c.id] = true end
  for i, c in ipairs(list) do
    local main, sub = c.id:match("^([^@][^/]*)/(.+)$")
    if main and present[main] then
      local nxt = list[i + 1]
      local last = not (nxt and nxt.id:match("^([^/]+)/") == main)
      c.display = (last and "└ " or "├ ") .. sub
    else
      c.display = c.id
    end
  end
  return list
end

-- ── The card: the collection under the cursor, in the preview ────────

local CARD_NS = vim.api.nvim_create_namespace("noethervim.snippets.card")

--- A card under construction: lines of segments `{ text, hl? }`.
local function card_builder()
  local lines, marks = {}, {}
  local b = {}
  function b.line(segments)
    local text, col = {}, 0
    for _, seg in ipairs(segments or {}) do
      local t = seg[1] or ""
      if seg[2] and #t > 0 then
        marks[#marks + 1] = { row = #lines, col = col, end_col = col + #t, hl = seg[2] }
      end
      text[#text + 1] = t
      col = col + #t
    end
    lines[#lines + 1] = table.concat(text)
  end
  --- A labelled row: the label in its own column.
  function b.field(label, segments)
    local row = { { ("%-16s"):format(label), "Comment" } }
    vim.list_extend(row, segments)
    b.line(row)
  end
  function b.result() return lines, marks end
  return b
end

local function plural(n, one, many) return n == 1 and one or (many or (one .. "s")) end

--- The selector a record names, in words.
local function selector_text(r)
  local parts = { r.file or (r.collection and "the collection") or r.tier }
  if r.name then parts[1] = r.name end
  if r.trigger then parts[1] = r.trigger .. (r.nth and r.nth > 1 and (" #" .. r.nth) or "") end
  if r.kind == "auto" then parts[#parts + 1] = "autosnippets" end
  parts[#parts + 1] = r.ft and ("for " .. r.ft) or "everywhere"
  return table.concat(parts, ", ")
end

--- Why a collection has its value here, in words.
local function why(c, s)
  local r = c.reason
  if not r then
    if c.tier == "user" then return "yours: they win on Tab" end
    return "nothing says otherwise"
  end
  -- `who·ft`: the dot is two bytes, so split on it as a string.
  local who, ft = r:match("^(.-)\194\183(.+)$")
  if not who then who = r end
  if who == "default" then
    if c.tier == "plugin" and ft then
      return ("NoetherVim's default for plugins in %s"):format(ft)
    end
    return s.default == "off" and "it ships off" or "NoetherVim's default"
  end
  local level = ({ you = "your choice", file = "your choice on its file", coll = "your choice" })[who] or who
  return level .. (ft and (", for " .. ft) or "")
end

--- The card's lines and highlights for one collection.
---@param s table snipdex.summary()
---@param F string[] the origin's filetypes
---@return string[] lines, table[] marks
local function card(s, F)
  local b = card_builder()
  local c = s
  local title = s.label
  if not title and s.tier == "user" then
    title = s.id == "@user" and "Your snippets" or ("Your snippets: " .. s.id:gsub("^@user/", ""))
  end
  b.line({ { title or s.id, "Title" } })
  -- Its filetypes by name when there are few, else how many.
  local served = vim.tbl_map(function(f) return f.ft end, s.fts or {})
  local what = { s.id ~= (title or s.id) and s.id or nil, owner(s),
    ({ lua = "Lua", vscode = "VS Code", snipmate = "SnipMate" })[s.formats[1] or ""] or (s.runtime and "added by code") or nil,
    s.file_count > 0 and (s.file_count .. " " .. plural(s.file_count, "file")) or nil,
    (#served > 0 and #served <= 3) and table.concat(served, ", ")
      or (s.ft_count > 0 and (s.ft_count .. " " .. plural(s.ft_count, "filetype")) or nil) }
  b.line({ { table.concat(vim.tbl_filter(function(x) return x ~= nil end, what), " · "), "Comment" } })
  b.line({ { string.rep("─", 56), "NonText" } })

  local here_fts = #F > 0 and table.concat(F, ", ") or "here"
  if s.applies then
    local value = s.value or "?"
    b.field(("Here (%s)"):format(here_fts), { { ("%-9s"):format(value), VALUE_HL[value] or "Normal" }, { why(c, s) } })
    if c.tier == "plugin" and value == "off" and (c.reason or ""):match("^default\194\183") then
      b.field("", { { "<a-f> switches it on for one filetype", "Comment" } })
    end
  else
    b.field(("Here (%s)"):format(here_fts), { { "does not apply: it serves no filetype of this buffer", "Comment" } })
  end
  -- Elsewhere: the other filetypes it serves, grouped by value.
  local groups, order = {}, {}
  for _, f in ipairs(c.fts or {}) do
    if not vim.tbl_contains(F, f.ft) then
      local v = f.value or f.state or "?"
      if not groups[v] then groups[v] = {} order[#order + 1] = v end
      table.insert(groups[v], f.ft)
    end
  end
  for i, v in ipairs(order) do
    local list = groups[v]
    -- Many filetypes (friendly-snippets serves 129) say how many; the
    -- ones you have used are under "Loaded so far".
    local shown = #list <= 5 and table.concat(list, ", ")
      or ("%d other %s"):format(#list, plural(#list, "filetype"))
    b.field(i == 1 and "Elsewhere" or "", { { ("%-9s"):format(v), VALUE_HL[v] or "Normal" }, { shown } })
  end
  if s.has_auto then
    local n = s.here.auto
    local text = s.only_auto and ("all %d fire as you type"):format(n)
      or s.gate == "on" and "fire as you type"
      or "held back: <c-a> lets them fire"
    b.field("Autosnippets", { { text } })
  end
  b.line({})

  local h = s.here
  if h.count == 0 and not s.loaded then
    b.field("In this buffer", { { "not loaded yet: <cr> loads it and lists its snippets", "Comment" } })
  elseif h.count == 0 then
    b.field("In this buffer", { { "none", "Comment" } })
  else
    local extra = {}
    if h.auto > 0 and h.auto < h.count then extra[#extra + 1] = ("%d %s"):format(h.auto, plural(h.auto, "autosnippet")) end
    if h.auto > 0 and h.auto == h.count then extra[#extra + 1] = "all autosnippets" end
    if h.not_on > 0 then extra[#extra + 1] = ("%d not on"):format(h.not_on) end
    b.field("In this buffer", { { ("%d %s"):format(h.count, plural(h.count, "snippet")) },
      { #extra > 0 and ("  (" .. table.concat(extra, ", ") .. ")") or "", "Comment" } })
    -- Files by their base name where those are unique (`latex.json`, not
    -- `snippets/latex.json`), else by their path in the collection.
    local base, unique = {}, true
    for _, f in ipairs(h.files) do
      local n = vim.fs.basename(f.file)
      if base[n] then unique = false end
      base[n] = true
    end
    local function shown(f)
      if f.file == "" then return "(added by code)" end
      return unique and vim.fs.basename(f.file) or f.file
    end
    local width = 0
    for _, f in ipairs(h.files) do width = math.max(width, vim.fn.strdisplaywidth(shown(f))) end
    width = math.min(width, 26)
    for _, f in ipairs(h.files) do
      local name = shown(f)
      if vim.fn.strdisplaywidth(name) > width then name = "…" .. vim.fn.strcharpart(name, vim.fn.strchars(name) - width + 1) end
      b.line({ { "  " }, { name .. string.rep(" ", width - vim.fn.strdisplaywidth(name)) },
        { ("%5d  "):format(f.count), "Number" }, { table.concat(f.examples, "  "), "Special" } })
    end
  end
  local others = vim.tbl_filter(function(x) return not vim.tbl_contains(F, x.ft) end, s.loaded_fts or {})
  if #others > 0 then
    b.field("Loaded so far", { { table.concat(vim.tbl_map(function(x) return ("%s %d"):format(x.ft, x.count) end, others), " · ") } })
  end
  b.line({})

  if #s.records == 0 then
    b.field("Your choices", { { "none", "Comment" } })
  else
    for i, r in ipairs(s.records) do
      b.field(i == 1 and "Your choices" or "", { { ("%-4s"):format(r.state), VALUE_HL[r.state] or "Normal" },
        { selector_text(r) }, { ("   line %s"):format(tostring(r.line)), "Comment" } })
    end
  end
  local copies = c.tier == "user" and s.holds or s.copies
  if #copies == 0 then
    b.field(c.tier == "user" and "Copies" or "Your copies", { { "none", "Comment" } })
  else
    for i, cp in ipairs(copies) do
      local from = c.tier == "user" and (" of " .. cp.collection) or ""
      b.field(i == 1 and (c.tier == "user" and "Copies" or "Your copies") or "",
        { { (cp.name or "?") .. from }, { ("  %s"):format(cp.status or "?"), cp.status == "expired" and "DiagnosticWarn" or "Comment" } })
    end
  end
  local notes = {}
  if h.shadowed > 0 then notes[#notes + 1] = ("%d lose on Tab to a snippet of a higher tier (shadowed)"):format(h.shadowed) end
  if h.may_lose > 0 then notes[#notes + 1] = ("%d may lose to a conditional snippet of yours"):format(h.may_lose) end
  for cause, n in pairs(h.unnamed) do notes[#notes + 1] = ("%d unnamed: %s"):format(n, cause) end
  for _, e in ipairs(s.load_errors) do notes[#notes + 1] = vim.fn.fnamemodify(e.path, ":~") .. " cannot load" end
  if #s.unknown_languages > 0 then
    notes[#notes + 1] = ("%d VS Code language %s match no filetype"):format(#s.unknown_languages,
      plural(#s.unknown_languages, "id", "ids"))
  end
  for i, n in ipairs(notes) do
    b.field(i == 1 and "Notes" or "", { { n, n:find("cannot load", 1, true) and "DiagnosticError" or nil } })
  end
  b.line({})
  local from = vim.tbl_map(function(p) return vim.fn.fnamemodify(p, ":~") end, s.roots)
  local how = ({ manifest = "its manifest", convention = "found by convention", user = "your root",
    runtime = "added from its code" })[s.provenance or ""]
  b.field("From", { { #from > 0 and table.concat(from, ", ") or (s.plugin or "?") }, { how and ("  (" .. how .. ")") or "", "Comment" } })
  return b.result()
end

local function collection_items(origin)
  local items = {}
  for _, c in ipairs(ordered(sd().collections({ win = origin }, { counts = true }))) do
    items[#items + 1] = { c = c, text = table.concat({ c.id, c.display or "", c.tier, owner(c), c.label or "", c.value or "" }, " ") }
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

  local items = collection_items(origin)
  local on_here = 0
  for _, it in ipairs(items) do
    if it.c and it.c.applies and it.c.value ~= "off" then on_here = on_here + 1 end
  end
  local n_coll = #vim.tbl_filter(function(it) return it.c ~= nil end, items)

  Snacks.picker({
    title = ("Collections (%s) · %d of %d on here"):format(#F > 0 and table.concat(F, ", ") or "no filetype",
      on_here, n_coll),
    items = items,
    -- The card: the collection under the cursor, as snipdex sums it up in
    -- the origin window (a summary loads nothing but the origin's
    -- filetypes, which are loaded already).
    preview = function(ctx)
      local item = ctx.item
      if item.orphan then return require("snacks.picker.preview").preview(ctx) end
      ctx.preview:reset()
      ctx.preview:wo({ number = false, relativenumber = false, signcolumn = "no", wrap = false })
      local ok, s = pcall(sd().summary, item.c.id, { win = origin })
      if not ok or not s then
        ctx.preview:set_lines({ "No summary for " .. item.c.id .. (ok and "" or (": " .. tostring(s))) })
        return
      end
      local lines, marks = card(s, F)
      ctx.preview:set_lines(lines)
      for _, m in ipairs(marks) do
        pcall(vim.api.nvim_buf_set_extmark, ctx.buf, CARD_NS, m.row, m.col, { end_col = m.end_col, hl_group = m.hl })
      end
    end,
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
      local g, ghl = glyph(c)
      local name = c.display or c.id
      if vim.fn.strdisplaywidth(name) > 20 then name = vim.fn.strcharpart(name, 0, 19) .. "…" end
      local ret = {} ---@type snacks.picker.Highlight[]
      ret[#ret + 1] = { g .. " ", ghl }
      ret[#ret + 1] = { ("%-8s"):format(value), VALUE_HL[value] or "Comment" }
      ret[#ret + 1] = { name .. string.rep(" ", math.max(1, 21 - vim.fn.strdisplaywidth(name))), "SnacksPickerLabel" }
      ret[#ret + 1] = { c.applies and ("%4d "):format(c.here or 0) or "   – ", "Number" }
      ret[#ret + 1] = { ("%-11s"):format(owner(c)), "Comment" }
      ret[#ret + 1] = { c.reason or (c.value == "on" and c.gate_reason == "default" and "held" or ""), "Comment" }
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
