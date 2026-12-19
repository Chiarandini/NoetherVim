--- Runs inside each terminal Neovim of the live harness (tests/live): what
--- the driver asks over RPC. Records snipdex's notices and every message,
--- and reads what the reader would see.
local P = {}

P.notices = {}
P.converted = {} -- records the converter wrote, by key

--- A record's key: its fields in the policy file's order.
function P.key(r)
  local out = {}
  for _, f in ipairs({ "tier", "collection", "file", "name", "trigger", "nth", "ft", "kind", "state" }) do
    out[#out + 1] = tostring(r[f] == nil and "" or r[f])
  end
  return table.concat(out, "|")
end

--- The picker the reader is in: the newest open one (a vim.ui.select
--- opens over the view that asked).
local function current()
  local ok, Snacks = pcall(require, "snacks")
  if not ok then return nil end
  local list = Snacks.picker.get()
  return list[#list]
end

--- Installed from the first line of the harness's init.lua, before
--- anything can load: a notice sent at startup is caught too.
function P.install()
  if P.installed then return end
  P.installed = true
  vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev)
    P.notices[#P.notices + 1] = ev.data
    -- What the converter wrote, so records() can leave it out.
    if ev.data and ev.data.kind == "converted" then
      for _, c in ipairs((ev.data.report or {}).converted or {}) do
        for _, r in ipairs(c.new or {}) do P.converted[P.key(r)] = true end
      end
    end
  end })
  P.lazy_updates = 0
  vim.api.nvim_create_autocmd("User", { pattern = "LazyUpdate", callback = function()
    P.lazy_updates = P.lazy_updates + 1
  end })
end

--- Whether a lazy.nvim window is open; with `close`, close it.
function P.lazy_window(close)
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "lazy" then
      if close then pcall(vim.api.nvim_win_close, w, true) end
      return true
    end
  end
  return false
end

--- Every message shown so far, oldest first: snacks' notifier history
--- (snacks replaces vim.notify after anything installed here could wrap
--- it), else what `:messages` holds.
function P.all_messages()
  local ok, Snacks = pcall(require, "snacks")
  if ok and package.loaded["snacks.notifier"] then
    local out = {}
    local list = Snacks.notifier.get_history({ reverse = false })
    table.sort(list, function(a, b) return (a.added or 0) < (b.added or 0) end)
    for _, n in ipairs(list) do out[#out + 1] = { msg = n.msg, level = n.level } end
    return out
  end
  return vim.tbl_map(function(l) return { msg = l } end,
    vim.split(vim.api.nvim_exec2("messages", { output = true }).output, "\n", { trimempty = true }))
end

--- The labels in the completion menu blink shows now.
function P.menu()
  local ok, cmp = pcall(require, "blink.cmp")
  if not ok or not cmp.is_menu_visible() then return {} end
  local out = {}
  for _, it in ipairs(cmp.get_items() or {}) do
    if it.source_id == "snippets" then out[#out + 1] = it.label end
  end
  return out
end

function P.line() return vim.api.nvim_get_current_line() end
function P.lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end

function P.kinds(kind)
  return vim.tbl_filter(function(n) return n.kind == kind end, P.notices)
end

--- The last messages, newest last.
function P.last_messages(n)
  local all, out = P.all_messages(), {}
  for i = math.max(1, #all - (n or 3) + 1), #all do out[#out + 1] = all[i].msg end
  return out
end

--- Messages containing `text` (plain), oldest first.
function P.messages_with(text)
  return vim.tbl_filter(function(m) return m.msg:find(text, 1, true) ~= nil end, P.all_messages())
end

--- The policy file's text, or nil.
function P.policy()
  local path = vim.fn.stdpath("config") .. "/snippet-policy.json"
  local fd = io.open(path, "rb")
  if not fd then return nil end
  local t = fd:read("*a")
  fd:close()
  return t
end

--- The policy file's records, decoded; nil when there is no file.
function P.all_records()
  local t = P.policy()
  if not t then return nil end
  local ok, doc = pcall(vim.json.decode, t)
  return ok and type(doc) == "table" and doc.records or { damaged = true }
end

--- The records a story's actions wrote: all but the converter's (on a copy
--- of a real config, the first start converts its old options), known
--- from its notice in this session.
function P.records()
  local all = P.all_records()
  if not all or all.damaged then return all end
  return vim.tbl_filter(function(r) return not P.converted[P.key(r)] end, all)
end

--- The open picker's rendered list, as the reader sees it, top to bottom.
function P.picker_lines()
  local picker = current()
  if not picker or not picker.list.win.buf then return nil end
  local out = {}
  for _, l in ipairs(vim.api.nvim_buf_get_lines(picker.list.win.buf, 0, -1, false)) do
    out[#out + 1] = vim.trim(l)
  end
  return out
end

function P.picker_title()
  local picker = current()
  return picker and picker.title
end

--- Put the collections view's cursor on a collection (or, with `orphan`,
--- on the orphaned choice whose name or file matches).
function P.coll_goto(id, orphan)
  local picker = current()
  if not picker then return false end
  for i, it in ipairs(picker:items()) do
    if (not orphan and it.c and it.c.id == id)
      or (orphan and it.orphan and (it.orphan.record.name == id or it.orphan.record.file == id)) then
      picker.list:view(i)
      return true
    end
  end
  return false
end

--- A collection's row in the open collections view, as data: value (n/a
--- when it does not apply), reason, and the count shown.
function P.coll_row(id)
  local picker = current()
  if not picker then return nil end
  for _, it in ipairs(picker:items()) do
    if it.c and it.c.id == id then
      -- The reason as the row shows it: an autosnippet gate held back by
      -- default reads "held".
      local reason = it.c.reason or (it.c.value == "on" and it.c.gate_reason == "default" and "held") or vim.NIL
      return { value = it.c.applies and (it.c.value or "?") or "n/a", reason = reason,
        here = it.c.here or 0, display = it.c.display or it.c.id }
    end
  end
  return nil
end

--- The preview window's lines (the collections view's card).
function P.preview_lines()
  local picker = current()
  local win = picker and picker.preview and picker.preview.win
  if not (win and win.buf and vim.api.nvim_buf_is_valid(win.buf)) then return nil end
  return vim.api.nvim_buf_get_lines(win.buf, 0, -1, false)
end

--- The rendered line the picker's cursor is on.
function P.picker_current_line()
  local picker = current()
  if not picker then return nil end
  local cur = picker.list.cursor - picker.list.top + 1
  local l = vim.api.nvim_buf_get_lines(picker.list.win.buf, cur - 1, cur, false)[1]
  return l and vim.trim(l)
end

--- The open snippet picker's rows: label, filetype, state, reason, and
--- whether the row applies in the origin buffer.
function P.picker_rows()
  local picker = current()
  if not picker then return nil end
  local out = {}
  for _, it in ipairs(picker:items()) do
    local r = it.row or it.c
    if r then
      out[#out + 1] = { label = r.triggers and table.concat(r.triggers, "/") or r.id, ft = r.ft,
        state = r.state or r.value, reason = r.reason, collection = r.collection or r.id, here = r.here }
    end
  end
  return out
end

--- Put the picker's cursor on the first row matching `pred`.
function P.picker_goto(label, collection, ft)
  local picker = current()
  if not picker then return false end
  for i, it in ipairs(picker:items()) do
    local r = it.row
    if r and vim.tbl_contains(r.triggers, label) and (not collection or r.collection == collection)
      and (not ft or r.ft == ft) then
      picker.list:view(i)
      return true
    end
  end
  return false
end

function P.picker_open() return require("snacks").picker.get()[1] ~= nil end

--- In a vim.ui.select picker (snacks), put the cursor on the item whose
--- text is `text`; true when found.
function P.select_goto(text)
  local picker = current()
  if not picker then return false end
  for i, it in ipairs(picker:items()) do
    local t = it.text or (it.item and tostring(it.item)) or ""
    if vim.trim(t) == text or (it.item and it.item == text) then
      picker.list:view(i)
      return true
    end
  end
  return false
end
function P.lazy_update_count() return P.lazy_updates or 0 end

--- A snippet's row as snipdex judges it in the current window.
function P.row(trigger, collection)
  for _, r in ipairs(require("snipdex").snippets({ win = 0 })) do
    if vim.tbl_contains(r.triggers, trigger) and (not collection or r.collection == collection) then return r end
  end
end

return P
