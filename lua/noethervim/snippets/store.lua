--- Remembers which snippets are switched off, and puts that back into effect.
---
--- THREE SOURCES, THREE DIFFERENT ANSWERS
--- `snippets_disabled` in `user/config.lua` answers "I never want this". It is
--- written by hand, travels with the config, and is never rewritten from here:
--- files under `lua/user/` belong to the reader.
---
--- The toggle file under `stdpath('state')` answers "not right now". It is
--- machine-owned, so this module writes it freely, and a config copied to
--- another machine arrives without it. That is the intended direction: a
--- missing toggle file means nothing is switched off, which fails silent
--- rather than wrong.
---
--- A snippet of yours wrapped in `replaces(...)` (noethervim.snippets)
--- answers "mine instead". The record is the snippet itself, so it travels
--- with your snippet files and lasts exactly as long as the copy does:
--- delete the copy and the original comes back.
---
--- When the toggle file disagrees with the config, the toggle wins, being the
--- later act, and `:checkhealth` reports the disagreement rather than hiding
--- it. A replacement is the exception: nothing switches the original back on
--- while your copy loads, because both would then be live under one trigger,
--- listed twice in the menu with LuaSnip's ordering deciding which expands.
--- The way back is deleting the copy, which is also the only way that
--- holds on every machine the copy reaches.
---
--- A SNIPPET OR A WHOLE FILE
--- A record without a trigger names every snippet in its file: the way to
--- switch a group off, since snippet authors already group by file
--- (environments, math, fonts). A record naming one snippet beats one naming
--- its file, so a file can be off with one of its snippets kept on. Between
--- two records of the same reach, the toggle file wins, as above, and a
--- replacement beats them all.
---
--- TWO SNIPPETS, ONE TRIGGER
--- A file may define a trigger twice on purpose (`iff` for prose and for
--- maths). A record names one of them by `nth`, its place among them in the
--- order the file writes them (noethervim.snippets.id.nth), which holds
--- through edits above them; a record without `nth` names them all. Older
--- records carry a `line` instead, which still works while it is exact.

local M = {}

local id_mod = require('noethervim.snippets.id')
local engine = require('noethervim.snippets.engine')

--- Snippets switched off with no record behind them, because LuaSnip did not
--- say where they came from and so there is nothing durable to write down.
--- They stay off for the session. Weak keys: a snippet object that a reload
--- replaced is dropped with it.
local session_off = setmetatable({}, { __mode = 'k' })

--- Set while `apply` runs, so the snippet-load event it fires itself is not
--- taken for a new load (see `install`).
local applying = false

local function toggle_path()
  return vim.fs.joinpath(
    vim.fn.stdpath('state'),
    'noethervim',
    'snippet-toggles.json'
  )
end

local warned_unreadable = false

--- @return table[] records each an identity plus a `state` field
---
--- A file that does not parse is set aside as `<name>.bad` rather than read
--- as empty: the next switch would otherwise write only itself back, and
--- every other choice would be gone without a word. Entries that are not
--- records (a hand edit gone wrong) are skipped, not fatal.
local function read_toggles()
  local path = toggle_path()
  if vim.fn.filereadable(path) == 0 then
    return {}
  end
  local ok, decoded = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
  end)
  if not ok or type(decoded) ~= 'table' or not vim.islist(decoded) then
    local bad = path .. '.bad'
    local moved = vim.uv.fs_rename(path, bad)
    if not warned_unreadable then
      warned_unreadable = true
      vim.notify(('noethervim: %s could not be read%s; snippets switched off on this '
        .. 'machine are back on until you switch them off again.')
        :format(vim.fn.fnamemodify(path, ':~'),
          moved and (', and is kept as ' .. vim.fn.fnamemodify(bad, ':t')) or ''),
        vim.log.levels.WARN)
    end
    return {}
  end
  return vim.tbl_filter(function(rec)
    return type(rec) == 'table' and type(rec.owner) == 'string' and type(rec.file) == 'string'
  end, decoded)
end

--- @param records table[]
local function write_toggles(records)
  require('noethervim.util').write_state(toggle_path(), vim.split(vim.json.encode(records), '\n'))
end

--- The reader's durable list, straight from their config.
--- @return table[]
local function read_blocklist()
  local list = require('noethervim.config').get().snippets_disabled
  return type(list) == 'table' and list or {}
end

--- Every snippet LuaSnip has loaded, both kinds, by filetype. Invalidated
--- snippets are the husks a file reload leaves behind and are skipped.
--- @return table<string, table[]>
local function loaded()
  local out = {}
  local ok, ls = pcall(require, 'luasnip')
  if not ok then return out end
  for _, kind in ipairs({ 'snippets', 'autosnippets' }) do
    for ft, list in pairs(ls.get_snippets(nil, { type = kind }) or {}) do
      out[ft] = out[ft] or {}
      for _, snip in ipairs(list) do
        if not snip.invalidated then table.insert(out[ft], snip) end
      end
    end
  end
  return out
end

--- Snippet identities for one pass, each worked out once: a pass compares
--- every snippet against every whole-file record, and an identity costs a
--- source lookup and an ownership check.
--- @return fun(snip: table, ft: string): noethervim.SnippetIdentity|nil
local function identities()
  local cache = {}
  return function(snip, ft)
    if cache[snip] == nil then cache[snip] = id_mod.identity(snip, ft) or false end
    return cache[snip] or nil
  end
end

--- Every record there is, from all three sources. Which one wins for a
--- given snippet is `wanted`'s business, decided per snippet, since two
--- records can name the same trigger in one file and mean different
--- snippets.
--- @param by_ft? table<string, table[]> loaded snippets, to save reading them again
--- @return table[] records each with `state` and `source`
function M.records(by_ft)
  by_ft = by_ft or loaded()
  local records = {}
  for _, rec in ipairs(read_toggles()) do
    table.insert(records,
      vim.tbl_extend('force', rec, { state = rec.state or 'off', source = 'toggle' }))
  end
  for _, blocked in ipairs(read_blocklist()) do
    table.insert(records, vim.tbl_extend('force', blocked, { state = 'off', source = 'config' }))
  end
  for ft, list in pairs(by_ft) do
    for _, snip in ipairs(list) do
      local r = snip.noethervim_replaces
      if type(r) == 'table' then
        table.insert(records, {
          ft = r.ft or ft, owner = r.owner, file = r.file, trigger = r.trigger,
          nth = r.nth, line = r.line, state = 'off', source = 'replaced', by = snip,
        })
      end
    end
  end
  return records
end

--- The live snippets a record names.
---
--- Without a trigger, every snippet of its file. With one, every snippet of
--- that file with that trigger, unless the file has the trigger more than
--- once (`iff` for prose and for maths) and the record says which: `nth`, or
--- in an older record an exact `line`. One that names none of them names
--- nothing rather than guessing. Without `ft`, every filetype the file serves.
--- @param rec table
--- @param by_ft table<string, table[]>
--- @param ident fun(snip: table, ft: string): noethervim.SnippetIdentity|nil
--- @return table[] snips
--- @return string|nil reason when there are none
local function resolve(rec, by_ft, ident)
  local out, ambiguous = {}, nil
  for ft, list in pairs(by_ft) do
    if rec.ft == nil or rec.ft == ft then
      local same = {}
      for _, snip in ipairs(list) do
        if rec.trigger == nil or snip.trigger == rec.trigger then
          local idty = ident(snip, ft)
          if idty and idty.owner == rec.owner and idty.file == rec.file then
            same[#same + 1] = { snip = snip, line = idty.line }
          end
        end
      end
      if rec.trigger and (rec.nth or rec.line) and #same > 1 then
        table.sort(same, function(a, b) return (a.line or 0) < (b.line or 0) end)
        local hit
        if rec.nth then
          hit = same[rec.nth] and same[rec.nth].snip
        else
          for _, entry in ipairs(same) do
            if entry.line == rec.line then hit = entry.snip end
          end
        end
        if hit then
          out[#out + 1] = hit
        elseif rec.nth then
          ambiguous = ('%s has %d snippets with this trigger, not %d')
            :format(rec.file, #same, rec.nth)
        else
          ambiguous = ('%d snippets share this trigger in %s and none is on line %s')
            :format(#same, rec.file, tostring(rec.line))
        end
      else
        for _, entry in ipairs(same) do out[#out + 1] = entry.snip end
      end
    end
  end
  if #out > 0 then return out end
  return out, ambiguous
    or (rec.trigger and 'no snippet with that trigger in that file' or 'no snippets loaded from that file')
end

--- How strongly a record speaks: one snippet beats a file, then the toggle
--- file beats the rest. A replacement beats everything (see `wanted`).
local function rank(rec)
  return (rec.trigger and 2 or 0) + (rec.source == 'toggle' and 1 or 0)
end

--- @class noethervim.SnippetWant
--- @field state 'on'|'off'
--- @field source 'toggle'|'config'|'replaced'
--- @field scope 'snippet'|'file'
--- @field record table the record that decided it
--- @field rank integer

--- What every record amounts to, per snippet, changing nothing.
---
--- The disagreements are snippets your config switches off and this machine
--- switches back on: the toggle wins, and `:checkhealth` says so.
--- @param by_ft? table<string, table[]>
--- @return table<table, noethervim.SnippetWant> want by snippet object
--- @return table[] unresolved records naming no live snippet; each has a reason
--- @return table[] disagreements each `{ blocked = config record, toggle = toggle record }`
function M.wanted(by_ft)
  by_ft = by_ft or loaded()
  local ident = identities()
  local want, unresolved, config_off = {}, {}, {}
  for _, rec in ipairs(M.records(by_ft)) do
    local snips, why = resolve(rec, by_ft, ident)
    if #snips == 0 then
      table.insert(unresolved, { record = rec, reason = why })
    end
    for _, snip in ipairs(snips) do
      if rec.source == 'config' and rec.state == 'off' then config_off[snip] = rec end
      local current = want[snip]
      local wins
      if rec.source == 'replaced' then
        wins = not current or current.source ~= 'replaced'
      else
        wins = not current or (current.source ~= 'replaced' and rank(rec) > current.rank)
      end
      if wins then
        want[snip] = {
          state = rec.state, source = rec.source, record = rec, rank = rank(rec),
          scope = rec.trigger and 'snippet' or 'file',
        }
      end
    end
  end
  local disagreements, seen = {}, {}
  for snip, w in pairs(want) do
    local blocked = config_off[snip]
    if blocked and w.source == 'toggle' and w.state == 'on' then
      seen[blocked] = seen[blocked] or {}
      if not seen[blocked][w.record] then
        seen[blocked][w.record] = true
        table.insert(disagreements, { blocked = blocked, toggle = w.record })
      end
    end
  end
  return want, unresolved, disagreements
end

--- Copies already warned about this session, by what they name.
local warned_stale = {}

--- Why a copy's `replaces(...)` names nothing, when that is worth saying: the
--- plugin is still installed but no longer has the file, or has the file
--- loaded but not that snippet. Most often the plugin renamed it, and then
--- the original is live again next to your copy. nil when the plugin is gone
--- or the file is not loaded (an optional set switched off): then there is
--- no original to collide with.
--- @param item { record: table, reason: string }
--- @param by_ft table<string, table[]>
--- @return string?
local function stale_reason(item, by_ft)
  local rec = item.record
  local ok, lazy_config = pcall(require, 'lazy.core.config')
  local plugin = ok and lazy_config.plugins[rec.owner] or nil
  if not (plugin and plugin.dir) then return nil end
  if not vim.uv.fs_stat(vim.fs.joinpath(plugin.dir, rec.file)) then
    return ('%s has no file %s any more'):format(rec.owner, rec.file)
  end
  if not rec.trigger then return nil end
  local file = vim.fn.fnamemodify(rec.file, ':t')
  for ft, list in pairs(by_ft) do
    if rec.ft == nil or rec.ft == ft then
      for _, snip in ipairs(list) do
        local idty = id_mod.identity(snip, ft)
        if idty and idty.owner == rec.owner and idty.file == rec.file then
          if item.reason and (item.reason:find('share this trigger', 1, true)
            or item.reason:find('snippets with this trigger, not', 1, true)) then
            return ('%s no longer has the `%s` your copy names (%s)')
              :format(file, rec.trigger, item.reason)
          end
          return ("%s's %s has no `%s` any more"):format(rec.owner, file, rec.trigger)
        end
      end
    end
  end
  return nil
end

--- Say, once a session for each, when a copy of yours replaces nothing.
--- `:checkhealth` lists these every time; this is for the moment it starts,
--- usually the first session after a plugin update.
--- @param unresolved table[]
--- @param by_ft table<string, table[]>
local function warn_stale(unresolved, by_ft)
  for _, item in ipairs(unresolved) do
    local rec = item.record
    if rec.source == 'replaced' then
      local key = table.concat({ rec.ft or '', rec.owner, rec.file, rec.trigger or '',
        tostring(rec.nth or rec.line or '') }, '\0')
      local why = not warned_stale[key] and stale_reason(item, by_ft)
      if why then
        warned_stale[key] = true
        local ok, ls = pcall(require, 'luasnip')
        local at = ok and rec.by and ls.snippet_source.get(rec.by)
        local where = at and at.file
          and (' (%s:%d)'):format(vim.fn.fnamemodify(at.file, ':t'), at.line or 0) or ''
        vim.notify(('Your copy of `%s`%s replaces nothing now: %s.\n'
          .. 'If the plugin renamed it, the original is live again beside your copy; '
          .. 'update the replaces(...) entry to name it.')
          :format(rec.trigger or vim.fn.fnamemodify(rec.file, ':t'), where, why),
          vim.log.levels.WARN)
      end
    end
  end
end

--- Put the remembered state back into effect: every snippet ends up as its
--- records say, and one no record switches off is on.
---
--- The second half is what lets a record go away. Deleting a copy of yours
--- that replaced a plugin's snippet reloads your file, not the plugin's, so
--- the original is still marked off; nothing would ever switch it back on
--- if only the records that exist were acted on.
---
--- Safe to call repeatedly: it compares against what each snippet is already
--- doing and only acts on a difference, so re-running after a snippet file
--- reloads costs nothing when nothing changed.
--- @return table[] unresolved records naming no live snippet; each has a reason
function M.apply()
  local by_ft = loaded()
  local want, unresolved = M.wanted(by_ft)
  local touched = {}

  for ft, list in pairs(by_ft) do
    for _, snip in ipairs(list) do
      local w = want[snip]
      local current = engine.state(snip)
      -- `current ~= 'off'` and not `== 'on'`: a snippet its author shipped
      -- hidden is out of the menu but still expands on its trigger, so it
      -- needs switching off like any other.
      if w and w.state == 'off' and current ~= 'off' then
        engine.disable(snip, ft, { refresh = false })
        touched[ft] = true
      elseif current == 'off' and not session_off[snip] and not (w and w.state == 'off') then
        engine.enable(snip, ft, { refresh = false })
        touched[ft] = true
      end
    end
  end

  -- One notification per filetype rather than one per snippet: the event is
  -- broadcast, and blink throws away its whole cache on each.
  local ls = require('luasnip')
  applying = true
  for ft in pairs(touched) do
    pcall(ls.refresh_notify, ft)
  end
  applying = false

  warn_stale(unresolved, by_ft)
  return unresolved
end

--- Write the toggle file so that, together with the other sources, `snips`
--- end up `want`, then apply it.
---
--- The file holds only what departs from the other sources: `target` is
--- written only if leaving it out would not already give `want`. So
--- switching something back to what the config or your copy already says
--- removes the record instead of writing a redundant one.
--- @param target table an identity, with or without a trigger
--- @param snips table[] the live snippets it names
--- @param want 'on'|'off'
--- @param drop fun(rec: table): boolean toggle records this act replaces
local function settle(target, snips, want, drop)
  local toggles = read_toggles()
  for i = #toggles, 1, -1 do
    if drop(toggles[i]) then table.remove(toggles, i) end
  end
  write_toggles(toggles)

  local base = M.wanted()
  local needed = false
  for _, snip in ipairs(snips) do
    local w = base[snip]
    -- A replaced snippet stays off whatever is written here, so it is no
    -- reason to write anything.
    if not (w and w.source == 'replaced') and (w and w.state or 'on') ~= want then
      needed = true
      break
    end
  end
  if needed then
    table.insert(toggles, vim.tbl_extend('force', target, { state = want }))
    write_toggles(toggles)
  end
  M.apply()
end

--- Switch a snippet off or on for this machine, and remember it.
---
--- A snippet a copy of yours replaces is not switched on: the reason is
--- 'replaced', and the third value is your copy.
--- @param snip table
--- @param ft string
--- @param want 'on'|'off'
--- @return boolean ok, string|nil reason, table|nil copy
function M.set(snip, ft, want)
  local w = M.wanted()[snip]
  if w and w.source == 'replaced' then
    if want == 'on' then return false, 'replaced', w.record.by end
    return true
  end
  local idty, why = id_mod.identity(snip, ft)
  if not idty then
    -- Takes effect, but there is no durable name to write down; charter
    -- point 10 refuses to invent one.
    if want == 'off' then
      session_off[snip] = true
      engine.disable(snip, ft)
    else
      session_off[snip] = nil
      engine.enable(snip, ft)
    end
    return false, why
  end
  -- Named by `nth` where its trigger is in the file more than once, never by
  -- line (see TWO SNIPPETS, ONE TRIGGER). Replaces the records that name
  -- this snippet, and only those: the other `iff` keeps its own.
  local by_ft, ident = loaded(), identities()
  local nth, total = id_mod.nth(snip, ft, by_ft[ft])
  local target = { ft = idty.ft, owner = idty.owner, file = idty.file, trigger = idty.trigger,
    nth = total > 1 and nth or nil }
  settle(target, { snip }, want, function(rec)
    return rec.trigger ~= nil and vim.tbl_contains((resolve(rec, by_ft, ident)), snip)
  end)
  return true
end

--- Switch every snippet in one file off or on for this machine.
---
--- Also forgets this machine's choices about single snippets in that file:
--- "the whole file off" means the whole file, including the snippet you
--- switched back on last week. Choices in your config stay, being yours.
--- @param ft string
--- @param owner string
--- @param file string path within the owner
--- @param want 'on'|'off'
function M.set_file(ft, owner, file, want)
  local target = { ft = ft, owner = owner, file = file }
  local snips = resolve(target, loaded(), identities())
  settle(target, snips, want, function(rec)
    return rec.ft == ft and rec.owner == owner and rec.file == file
  end)
end

--- @return string path of the machine-owned toggle file
function M.path()
  return toggle_path()
end

--- What the records currently amount to, changing nothing.
---
--- Separate from `apply` on purpose: `:checkhealth` must be able to say what
--- is switched off without switching anything off as a side effect of being
--- asked.
--- @return table report counts, disagreements and records naming no snippet
function M.audit()
  local want, unresolved, disagreements = M.wanted()
  local report = {
    off_config = 0,
    off_toggle = 0,
    off_replaced = 0,
    on_override = 0,
    file_records = 0,
    unresolved = unresolved,
    disagreements = disagreements,
    path = toggle_path(),
  }
  for _, w in pairs(want) do
    if w.state == 'off' then
      local key = 'off_' .. w.source
      report[key] = report[key] + 1
    elseif w.source == 'toggle' then
      report.on_override = report.on_override + 1
    end
  end
  for _, rec in ipairs((M.records())) do
    if not rec.trigger then report.file_records = report.file_records + 1 end
  end
  return report
end

--- Re-apply after every load, so a disable outlives the file being saved.
---
--- LuaSnip re-runs a snippet file when it is written and builds fresh snippet
--- objects, which carry none of the fields this module sets. Without this the
--- disable would appear to work until the first edit and then quietly stop.
--- The same pass picks up a `replaces(...)` copy as soon as its file loads.
---
--- TWO FLAGS, NOT ONE
--- `applying` drops the events `apply` itself causes: it calls
--- `refresh_notify`, which fires the very event being handled. `scheduled`
--- collapses a burst into one pass, because startup fires the event once per
--- filetype and each pass would otherwise walk every record again.
---
--- The known gap: a genuine load landing in the same tick as our own refresh
--- is dropped with it. The next load re-applies, and `apply` acts only on
--- differences, so the cost of that is one pass, not a wrong state.
function M.install()
  local scheduled = false
  vim.api.nvim_create_autocmd('User', {
    pattern = 'LuasnipSnippetsAdded',
    group = vim.api.nvim_create_augroup('NoetherVimSnippetState', { clear = true }),
    desc = 'noethervim: re-apply switched-off snippets after a snippet load',
    callback = function()
      if applying or scheduled then
        return
      end
      scheduled = true
      vim.schedule(function()
        scheduled = false
        local ok, err = pcall(M.apply)
        if not ok then
          vim.notify(
            'noethervim: could not re-apply snippet state: ' .. tostring(err),
            vim.log.levels.WARN
          )
        end
      end)
    end,
  })
end

return M
