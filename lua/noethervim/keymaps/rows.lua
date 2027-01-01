--- Distro mappings as data ("rows").
---
--- A unit declares its keys in its anchor plugin's spec rather than in that
--- plugin's lazy.nvim `keys`:
---
---   specs = { { "NoetherVim", optional = true,
---     opts = require("noethervim.keymaps.rows").contribute("dial.nvim", {
---       { "<C-a>", increment, desc = "increment" },
---     }) } }
---
--- setup() maps every row once, at startup, through a sourced file, so each
--- mapping carries NoetherVim's script id. Nothing maps a row again later,
--- which is what makes your `vim.keymap.set` and `vim.keymap.del` stick: a
--- lazy.nvim `keys` entry is mapped again every time its plugin loads.
---
--- A row is skipped when:
---   - a mapping of yours (or another plugin's) is already on the key; one of
---     Neovim's own default mappings is replaced as usual
---   - its owner plugin is not in the spec, or its spec says `{ lhs, false }`
---   - its `set` (or one of them) is switched off: `keymaps = { remaps =
---     false }` in lua/config.lua
---
--- Buffer rows map buffer-local keys: `ft` rows on FileType for their
--- filetype, `profile` rows on FileType for their profile, `lsp` rows on
--- LspAttach when the server supports the method, and `ts` rows on FileType
--- when the buffer's language, or one injected into it (the code in a
--- markdown fence), defines the treesitter capture they act on.
--- When two kinds want one key, the higher in KINDS below takes it.
--- A buffer row skips a buffer mapping that is not NoetherVim's (yours from
--- after/ftplugin, which runs first, or a filetype plugin's), and a global
--- mapping your config made (user_layer.made_by_config), which its
--- buffer-local key would otherwise hide. It does not skip a global mapping
--- a plugin made: the buffer's key is the more specific one. That is
--- why this is narrower than the "yours" global rows yield to, which counts
--- any source but NoetherVim and Neovim: mini.ai's global `a` / `i` are such
--- a source, and carry init.lua's script id besides, so yielding to them
--- would drop the text objects everywhere. A
--- filetype change removes the old filetype's rows before the new
--- filetype's plugins load, or before the new filetype's rows in a buffer
--- kept from b:undo_ftplugin (util.keep_undo_back).
---
--- Fields: see noethervim.Row in types.lua.

local M = {}

local NOT_OPTS = { owner = true, set = true, mode = true, ft = true, profile = true, lsp = true, ts = true,
  verb = true, _source = true }

local home = vim.env.HOME and vim.fs.normalize(vim.env.HOME)

--- `path` with the home directory written as `~`, without a call into Vim.
---@param path string
local function tilde(path)
  if home and path:sub(1, #home + 1) == home .. "/" then return "~" .. path:sub(#home + 1) end
  return path
end

---@param x any
---@return table
local function list(x)
  if x == nil then return {} end
  return type(x) == "table" and x or { x }
end

--- The rhs and nvim_set_keymap() options for a row, with vim.keymap.set's
--- defaults; called directly, it costs a fraction of vim.keymap.set at the
--- few hundred rows mapped during startup.
---@param row noethervim.Row
---@return string rhs, table opts
local function keymap_args(row)
  local opts = {}
  for k, v in pairs(row) do
    if type(k) == "string" and not NOT_OPTS[k] then opts[k] = v end
  end
  local rhs, remap = row[2], opts.remap
  opts.remap = nil
  -- A <Plug> target only works remapped, as lazy.nvim's keys assume too.
  if remap == nil and type(rhs) == "string" and rhs:lower():find("^<plug>") then remap = true end
  opts.noremap = not remap
  -- Only for a Lua callback. A string rhs is a Vimscript expression whose
  -- <> notation is converted once, when it is mapped, as with `:map <expr>`;
  -- converting its result again turns a returned <Plug> into typed text.
  if opts.expr and type(rhs) == "function" and opts.replace_keycodes ~= false then opts.replace_keycodes = true end
  if type(rhs) == "function" then
    opts.callback = rhs
    rhs = ""
  end
  return rhs --[[@as string]], opts
end

--- A row's `<Plug>` target exists only once its owner has loaded. Until
--- then a stand-in on the target loads the owner, which defines the real
--- target over it, and passes the key through: what lazy.nvim's own key
--- triggers do, moved one step down so the row itself never changes.
local stubbed = {} ---@type table<string, true>
---@param row noethervim.Row
---@param mode string
local function stub_target(row, mode)
  local plug = type(row[2]) == "string" and row[2]:match("^<[Pp][Ll][Uu][Gg]>%b()$")
  if not plug or not row.owner or vim.startswith(row[1]:lower(), "<plug>") then return end
  local plugin = require("lazy.core.config").plugins[row.owner]
  if not plugin or plugin._.loaded or stubbed[mode .. plug] then return end
  if not vim.tbl_isempty(vim.fn.maparg(plug, mode, false, true)) then return end
  stubbed[mode .. plug] = true
  vim.keymap.set(mode, plug, function()
    pcall(vim.keymap.del, mode, plug)
    require("lazy.core.loader").load(plugin, { keys = plug })
    return "<Ignore>" .. plug
  end, { expr = true, remap = true, desc = "load " .. row.owner })
end

--- Where a row was declared, for `:NoetherVim where`.
---@param row noethervim.Row
local function source_of(row)
  if row._source then return row._source end
  local rhs = row[2]
  if type(rhs) == "function" then
    local info = debug.getinfo(rhs, "S")
    -- By its whole path: Neovim's own functions (`vim.lsp.buf.hover`) carry a
    -- bare `vim/lsp/buf.lua`, which says nothing about the row.
    if info.source:sub(1, 2) == "@/" then
      return tilde(info.source:sub(2)) .. ":" .. info.linedefined
    end
  end
  return row.owner and (row.owner .. "'s row") or "a NoetherVim row"
end

--- Rows after replacement by identity (mode, lhs, ft, profile, lsp, ts): a later row
--- replaces an earlier one, and a row whose rhs is `false` removes it.
---@param rows noethervim.Row[]
---@return { row: noethervim.Row, mode: string }[]
function M.resolve(rows)
  local by, order = {}, {}
  for _, row in ipairs(rows or {}) do
    local modes = list(row.mode)
    if #modes == 0 then modes = { "n" } end
    for _, mode in ipairs(modes) do
      local fts = list(row.ft)
      table.sort(fts)
      local id = table.concat({ mode, vim.keycode(row[1]), table.concat(fts, ","), tostring(row.profile or ""),
        tostring(row.lsp or ""), table.concat(list(row.ts), ",") }, "\0")
      if not by[id] then table.insert(order, id) end
      by[id] = { row = row, mode = mode }
    end
  end
  local out = {}
  for _, id in ipairs(order) do
    if by[id].row[2] ~= false then table.insert(out, by[id]) end
  end
  return out
end

--- `{ lhs, false }` entries on a plugin's spec, as "mode keycode" keys. An
--- entry with no `mode` removes the key in every mode ("* keycode"): lazy.nvim
--- reads it as Normal mode, where a row that exists only in Visual and
--- Operator-pending mode (`ac`) would never be found. The spec is read once
--- per plugin: it does not change after startup.
local removed_cache = {} ---@type table<string, table<string, true>>
---@param plugin table
local function removed_keys(plugin)
  if removed_cache[plugin.name] then return removed_cache[plugin.name] end
  local out = {}
  local ok, keys = pcall(require("lazy.core.plugin").values, plugin, "keys", true)
  for _, key in ipairs(ok and keys or {}) do
    if type(key) == "table" and key[2] == false and type(key[1]) == "string" then
      local modes = list(key.mode)
      if #modes == 0 then modes = { "*" } end
      for _, m in ipairs(modes) do
        for _, single in ipairs(m == "v" and { "v", "x", "s" } or { m }) do
          out[single .. " " .. vim.keycode(key[1])] = true
        end
      end
    end
  end
  removed_cache[plugin.name] = out
  return out
end

--- Why a row is off, or nil when it is on.
---@param row noethervim.Row
---@param mode string
---@return string? why, boolean? removed your spec says `{ lhs, false }`
function M.off(row, mode)
  local sets = row.set and require("noethervim.config").get().keymaps
  if type(sets) == "table" then
    for _, set in ipairs(list(row.set)) do
      if sets[set] == false then
        return "set `" .. set .. "` is off in lua/config.lua"
      end
    end
  end
  if not row.owner then return nil end
  local plugin = require("lazy.core.config").plugins[row.owner]
  if not plugin or plugin._.cond == false then return row.owner .. " is not enabled" end
  local removed = removed_keys(plugin)
  local keycode = vim.keycode(row[1])
  if removed[mode .. " " .. keycode] or removed["* " .. keycode] then
    return "{ \"" .. row[1] .. "\", false } on " .. row.owner, true
  end
end

--- A row's kind, or nil for a global row. See KINDS.
---@param row noethervim.Row
---@return string?
local function kind_of(row)
  return row.ft and "ft" or row.profile and "profile" or row.lsp and "lsp" or row.ts and "ts" or nil
end

---@param row noethervim.Row
---@param mode string
---@return noethervim.DefaultRecord
local function record(row, mode)
  return { kind = "map", name = row[1], mode = mode, source = source_of(row), plugin = row.owner, desc = row.desc,
    verb = row.verb, buffer = kind_of(row) and true or nil }
end

--- Whether a global row may be mapped now: not off, and no mapping of
--- yours on the key. A row that may not is recorded for `:NoetherVim where`.
---@param row noethervim.Row
---@param mode string
---@return boolean
function M.free(row, mode)
  local default = require("noethervim.default")
  local rec = record(row, mode)
  local why, removed = M.off(row, mode)
  if why then
    rec.by, rec.off, rec.removed = why, true, removed
    table.insert(default.yielded, rec)
    return false
  end
  local m = default.blocking(mode, row[1])
  if m then
    default.note_map(rec, m)
    return false
  end
  return true
end

--- Map one global row now, unless something keeps it off. Mapped from the
--- caller's script context: a sourced file signs it.
---@param row noethervim.Row
---@param mode string
function M.map_global(row, mode)
  if not M.free(row, mode) then return end
  stub_target(row, mode)
  local rhs, opts = keymap_args(row)
  vim.api.nvim_set_keymap(mode, row[1], rhs, opts)
  require("noethervim.default").note_map(record(row, mode))
end

--- A buffer mapping on `lhs` that neither NoetherVim nor Neovim made.
---@param buf integer
local function buffer_claim(buf, mode, lhs)
  local class = require("noethervim.default").class
  local raw = vim.keycode(lhs)
  for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
    if (m.lhsraw == raw or m.lhsrawalt == raw) and class(m.sid) ~= "distro" and class(m.sid) ~= "runtime" then
      return m
    end
  end
end

--- A global mapping on `lhs` that your config made, which a buffer row would
--- hide in its buffer. Not one a plugin made: its global key is the less
--- specific one, and a buffer row is mapped over it as Vim would. Whatever holds the key now is asked,
--- so a global key of NoetherVim's that you mapped over counts as yours.
---@param mode string
---@param lhs string
local function global_claim(mode, lhs)
  local m = require("noethervim.default").global(mode, lhs)
  if not m then return end
  if require("noethervim.user_layer").made_by_config(m, mode) then return m end
end

--- The kinds of buffer row, by rank: a row maps over a key a lower kind
--- holds in the buffer, and leaves one an equal or higher kind holds.
---   ft       a filetype's keys (`ft = "tex"`), the most specific
---   profile  a profile's keys (`profile = "writing"`)
---   lsp      keys for a method a server supports (`lsp = "textDocument/rename"`)
---   ts       text objects for a treesitter capture (`ts = "@function.outer"`)
--- A `filetype` kind belongs to the buffer's filetype: its rows go when the
--- filetype changes, before the new filetype's plugins load. An `lsp` row
--- goes when the last server that supports its method detaches.
local KINDS = {
  ft      = { rank = 4, filetype = true },
  profile = { rank = 3, filetype = true },
  lsp     = { rank = 2, filetype = false },
  ts      = { rank = 1, filetype = true },
}

local noted = {} ---@type table<string, true>

--- Remove NoetherVim's buffer mapping on `lhs`, and only that: a mapping
--- made over it since (yours, from an LspAttach autocmd of your own) stays.
---@param buf integer
---@param mode string
---@param lhs string
local function unmap(buf, mode, lhs)
  local raw = vim.keycode(lhs)
  for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
    if m.lhsraw == raw or m.lhsrawalt == raw then
      if require("noethervim.default").class(m.sid) == "distro" then
        pcall(vim.api.nvim_buf_del_keymap, buf, mode, lhs)
      end
      return
    end
  end
end

--- Map buffer rows of one kind.
---@param buf integer
---@param entries { row: noethervim.Row, mode: string }[]
---@param kind string
local function map_buffer(buf, entries, kind)
  if #entries == 0 then return end
  local ours = vim.b[buf].noethervim_rows or {}
  local undo = vim.b[buf].noethervim_filetype_rows or {}
  local lsp_keys = vim.b[buf].noethervim_lsp_rows or {}
  local sources = vim.b[buf].noethervim_row_sources or {}
  local rank, filetype = KINDS[kind].rank, KINDS[kind].filetype
  for _, e in ipairs(entries) do
    local row, mode = e.row, e.mode
    local key = mode .. " " .. vim.keycode(row[1])
    local held = ours[key]
    -- A key a row of this kind or a higher one holds stays: lazy.nvim fires
    -- FileType again when it loads a plugin for the filetype, and a second
    -- server attaches. Asked first, because the questions below read every
    -- global mapping when the buffer has one of its own on the key.
    if not (held and KINDS[held].rank >= rank) then
      local off, removed = M.off(row, mode)
      local claim = not off and (buffer_claim(buf, mode, row[1]) or global_claim(mode, row[1])) or nil
      -- One record per key, not per buffer: `where` needs the fact, not a log.
      if (off or claim) and not noted[key] then
        noted[key] = true
        local rec = record(row, mode)
        if off then
          rec.by, rec.off, rec.removed = off, true, removed
          table.insert(require("noethervim.default").yielded, rec)
        else
          require("noethervim.default").note_map(rec, claim)
        end
      end
      if not off and not claim then
        stub_target(row, mode)
        local rhs, opts = keymap_args(row)
        vim.api.nvim_buf_set_keymap(buf, mode, row[1], rhs, opts)
        if filetype and not (held and KINDS[held].filetype) then undo[#undo + 1] = { mode, row[1], key } end
        if kind == "lsp" then lsp_keys[key] = { mode, row[1], row.lsp } end
        ours[key] = kind
        sources[key] = source_of(row)
      end
    end
  end
  vim.b[buf].noethervim_rows = ours
  vim.b[buf].noethervim_lsp_rows = lsp_keys
  vim.b[buf].noethervim_row_sources = sources
  if #undo > 0 then
    vim.b[buf].noethervim_filetype_rows = undo
    require("noethervim.util").undo_ftplugin(buf,
      [[exe 'lua require("noethervim.keymaps.rows").undo_filetype()']])
  end
end

--- Remove the current buffer's filetype rows. Run when its filetype changes
--- (util.undo_ftplugin), so the old filetype's keys (`zg` in tex) neither
--- linger in the new one nor keep its own plugins off them. A server's key
--- that one of them had outranked comes back on the FileType that follows.
function M.undo_filetype()
  local buf = vim.api.nvim_get_current_buf()
  local ours = vim.b[buf].noethervim_rows or {}
  local sources = vim.b[buf].noethervim_row_sources or {}
  for _, k in ipairs(vim.b[buf].noethervim_filetype_rows or {}) do
    unmap(buf, k[1], k[2])
    ours[k[3]], sources[k[3]] = nil, nil
  end
  vim.b[buf].noethervim_rows = ours
  vim.b[buf].noethervim_row_sources = sources
  vim.b[buf].noethervim_filetype_rows = nil
end

--- Where the buffer row mapped on `lhs` in `buf` is declared, for
--- `:NoetherVim where`: a string right-hand side carries no line of its own.
---@param buf integer
---@param mode string
---@param lhs string
---@return string?
function M.buffer_source(buf, mode, lhs)
  return (vim.b[buf].noethervim_row_sources or {})[mode .. " " .. vim.keycode(lhs)]
end

--- `buf`'s languages: its filetype's, and each one injected into it that
--- has been parsed (the code in a markdown fence, once it is on screen).
---@param buf integer
---@return string[]
local function languages(buf)
  local ft = vim.bo[buf].filetype
  local set = { [vim.treesitter.language.get_lang(ft) or ft] = true }
  local ok, parser = pcall(vim.treesitter.get_parser, buf, nil, { error = false })
  if ok and parser then
    local function walk(ltree)
      set[ltree:lang()] = true
      for _, child in pairs(ltree:children()) do walk(child) end
    end
    walk(parser)
  end
  local out = vim.tbl_keys(set)
  table.sort(out)
  return out
end

--- The captures the textobjects queries of `langs` define, as "@name"
--- keys. The queries are Neovim's cached ones, and that cache is reset when
--- the runtimepath changes, so a query a plugin extends later is seen then.
---@param langs string[]
---@return table<string, true>
local function captures(langs)
  local found = {}
  for _, lang in ipairs(langs) do
    local ok, query = pcall(vim.treesitter.query.get, lang, "textobjects")
    for _, name in ipairs(ok and query and query.captures or {}) do
      found["@" .. name] = true
    end
  end
  return found
end

local watched = setmetatable({}, { __mode = "k" }) ---@type table<vim.treesitter.LanguageTree, true>
local remapping = {} ---@type table<integer, true>

--- Map `buf`'s buffer rows again when a language is first injected into it:
--- a markdown buffer learns it holds Python when the fence is parsed, which
--- is after its FileType. Scheduled, as the parse that finds it may be a
--- redraw's, and once for the languages one parse finds. A key stays once
--- mapped, for the filetype's life, when the last fence of its language goes.
---@param buf integer
local function watch(buf)
  local ok, parser = pcall(vim.treesitter.get_parser, buf, nil, { error = false })
  if not ok or not parser or watched[parser] then return end
  watched[parser] = true
  parser:register_cbs({
    on_child_added = function()
      if remapping[buf] then return end
      remapping[buf] = true
      vim.schedule(function()
        remapping[buf] = nil
        if vim.api.nvim_buf_is_valid(buf) then M.remap(buf) end
      end)
    end,
  }, true)
end

---@alias noethervim.RowEntry { row: noethervim.Row, mode: string }
local by_ft = {} ---@type table<string, noethervim.RowEntry[]>
local by_profile = {} ---@type table<string, noethervim.RowEntry[]>
local lsp_rows = {} ---@type noethervim.RowEntry[]
local ts_rows = {} ---@type noethervim.RowEntry[]

--- Map the `lsp` rows whose method `clients` support, those attached to
--- `buf` by default, the client `leaving` left out.
---@param buf integer
---@param clients? vim.lsp.Client[]
---@param leaving? integer client id
local function map_lsp(buf, clients, leaving)
  clients = vim.tbl_filter(function(c) return c.id ~= leaving end, clients or vim.lsp.get_clients({ bufnr = buf }))
  if #clients == 0 then return end
  map_buffer(buf, vim.tbl_filter(function(e)
    for _, client in ipairs(clients) do
      if e.row.lsp == true or client:supports_method(e.row.lsp, buf) then return true end
    end
    return false
  end, lsp_rows), "lsp")
end

local map_buffer_rows

--- Remove the `lsp` rows no server left on `buf` supports, once `leaving`
--- detaches, and map what they had taken a key from.
---@param buf integer
---@param leaving integer client id
local function unmap_lsp(buf, leaving)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local ours = vim.b[buf].noethervim_rows or {}
  local lsp_keys = vim.b[buf].noethervim_lsp_rows or {}
  local others = vim.tbl_filter(function(c) return c.id ~= leaving end, vim.lsp.get_clients({ bufnr = buf }))
  local sources = vim.b[buf].noethervim_row_sources or {}
  local removed = false
  for key, k in pairs(lsp_keys) do
    local kept = false
    for _, client in ipairs(others) do
      kept = kept or k[3] == true or client:supports_method(k[3], buf)
    end
    if not kept then
      if ours[key] == "lsp" then
        unmap(buf, k[1], k[2])
        ours[key], sources[key] = nil, nil
        removed = true
      end
      lsp_keys[key] = nil
    end
  end
  vim.b[buf].noethervim_rows = ours
  vim.b[buf].noethervim_lsp_rows = lsp_keys
  vim.b[buf].noethervim_row_sources = sources
  -- A lower kind's key (a text object) the server's key had taken.
  if removed then map_buffer_rows(buf, leaving) end
end

--- Map `buf`'s buffer rows, kind by kind in rank order: on FileType, again
--- for a buffer whose parser arrived after it, and after a server detaches,
--- for a key its row had taken (`leaving` is that server). The `lsp` rows
--- of servers already attached are mapped too: a filetype row of the old
--- filetype may have outranked one.
---@param buf integer
---@param leaving? integer client id
function map_buffer_rows(buf, leaving)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local ft = vim.bo[buf].filetype
  if ft == "" then return end
  map_buffer(buf, by_ft[ft] or {}, "ft")
  local profile = require("noethervim.profiles").of(buf)
  map_buffer(buf, profile and by_profile[profile] or {}, "profile")
  map_lsp(buf, nil, leaving)
  if #ts_rows == 0 then return end
  watch(buf)
  local found = captures(languages(buf))
  map_buffer(buf, vim.tbl_filter(function(e)
    for _, capture in ipairs(list(e.row.ts)) do
      if found[capture] then return true end
    end
    return false
  end, ts_rows), "ts")
end

--- For `:NoetherVim where`: the `ts` rows on `lhs` in `mode`, each with
--- where it is declared and whether one of `buf`'s languages defines its
--- capture.
---@param lhs string
---@param mode string
---@param buf integer
---@return { row: noethervim.Row, source: string, defined: boolean, langs: string[] }[]
function M.ts_rows_on(lhs, mode, buf)
  local out, id = {}, vim.keycode(lhs)
  local langs = vim.bo[buf].filetype ~= "" and languages(buf) or {}
  local found = captures(langs)
  for _, e in ipairs(ts_rows) do
    if e.mode == mode and vim.keycode(e.row[1]) == id then
      local defined = false
      for _, capture in ipairs(list(e.row.ts)) do defined = defined or found[capture] == true end
      table.insert(out, { row = e.row, source = source_of(e.row), defined = defined,
        langs = #langs > 0 and langs or { "no filetype" } })
    end
  end
  return out
end

--- Map `buf`'s buffer rows again, for a buffer whose parser arrived after
--- its FileType: a parser installed mid-session. Through an autocmd setup()
--- made, so the mappings carry NoetherVim's script id as on FileType.
---@param buf integer
function M.remap(buf)
  vim.api.nvim_exec_autocmds("User", { pattern = "NoetherVimBufferRows", data = buf, modeline = false })
end

--- Buffer rows declared from core files through M.map. apply() takes them
--- with the rows from specs; setup() sources the core files before it.
local core = {} ---@type noethervim.Row[]

--- Map every row: global rows now, buffer rows from autocmds made here.
--- Call it from a sourced file so the mappings are signed.
---@param rows noethervim.Row[]
function M.apply(rows)
  local declared = core
  core = {}
  local ok, resolved = pcall(M.resolve, vim.list_extend(declared, rows or {}))
  if not ok then
    vim.notify("NoetherVim: could not read the key rows: " .. tostring(resolved), vim.log.levels.ERROR)
    return
  end
  local broken = {}
  by_ft, by_profile, lsp_rows, ts_rows = {}, {}, {}, {}
  for _, e in ipairs(resolved) do
    local kind = kind_of(e.row)
    if kind == "ft" then
      for _, ft in ipairs(list(e.row.ft)) do
        by_ft[ft] = by_ft[ft] or {}
        table.insert(by_ft[ft], e)
      end
    elseif kind == "profile" then
      by_profile[e.row.profile] = by_profile[e.row.profile] or {}
      table.insert(by_profile[e.row.profile], e)
    elseif kind == "lsp" then
      table.insert(lsp_rows, e)
    elseif kind == "ts" then
      table.insert(ts_rows, e)
    else
      local mapped, err = pcall(M.map_global, e.row, e.mode)
      if not mapped then
        table.insert(broken, ("%s %s (%s): %s"):format(e.mode, tostring(e.row[1]), e.row.owner or "?", err))
      end
    end
  end
  if #broken > 0 then
    vim.notify("NoetherVim: key rows not mapped:\n" .. table.concat(broken, "\n"), vim.log.levels.ERROR)
  end

  local group = vim.api.nvim_create_augroup("noethervim.rows", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(ev)
      -- First, the old filetype's keys in a buffer kept from b:undo_ftplugin
      -- (util.keep_undo_back). This is NoetherVim's first FileType handler.
      require("noethervim.util").run_kept_undo(ev.buf)
      map_buffer_rows(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "NoetherVimBufferRows",
    callback = function(ev) map_buffer_rows(ev.data) end,
  })
  if #lsp_rows > 0 then
    vim.api.nvim_create_autocmd("LspAttach", {
      group = group,
      callback = function(ev)
        local client = vim.lsp.get_client_by_id(ev.data.client_id)
        if client then map_lsp(ev.buf, { client }) end
      end,
    })
    vim.api.nvim_create_autocmd("LspDetach", {
      group = group,
      callback = function(ev) unmap_lsp(ev.buf, ev.data.client_id) end,
    })
    -- A server may name methods after it has attached, as jdtls does, and
    -- Neovim has no event for it.
    local register = vim.lsp.handlers["client/registerCapability"]
    vim.lsp.handlers["client/registerCapability"] = function(err, params, ctx, ...)
      local answer = register(err, params, ctx, ...)
      local client = vim.lsp.get_client_by_id(ctx.client_id)
      for buf in pairs(client and client.attached_buffers or {}) do M.remap(buf) end
      return answer
    end
  end
end

--- `rows`, each stamped with `owner` unless it names its own: the rows a
--- unit contributes from its anchor's spec.
---@param owner string lazy.nvim name of the anchor plugin
---@param rows noethervim.Row[]
---@return noethervim.Row[]
function M.owned(owner, rows)
  for _, row in ipairs(rows) do
    row.owner = row.owner or owner
  end
  return rows
end

--- The `opts` for a unit's NoetherVim fragment: appends `rows`, stamped
--- with `owner`, to what other units contributed, and merges `sections`
--- (`g`, `startup`, `segments`, `busy`, `gutter`, each keyed by name) over
--- theirs.
---
---   specs = { { "NoetherVim", optional = true,
---     opts = require("noethervim.keymaps.rows").contribute("dial.nvim", { ... }) } }
---
--- A function rather than a table: lazy.nvim's `opts_extend` only reaches
--- fragments merged after the one that declares it, and a unit's spec can
--- be read before NoetherVim's own. One fragment per unit rather than one
--- per section: lazy.nvim chains a plugin's fragments as metatables, so each
--- one makes every later lookup on NoetherVim's spec a step longer.
---@param owner string lazy.nvim name of the anchor plugin
---@param rows noethervim.Row[]
---@param sections? noethervim.HostOpts
---@return fun(plugin: table, opts: noethervim.HostOpts): noethervim.HostOpts
function M.contribute(owner, rows, sections)
  M.owned(owner, rows)
  return function(_, opts)
    opts.rows = opts.rows or {}
    vim.list_extend(opts.rows, rows)
    for name, section in pairs(sections or {}) do
      opts[name] = vim.tbl_extend("force", opts[name] or {}, section)
    end
    return opts
  end
end

--- `file:line` of the function `level` frames above the caller.
---@param level integer
---@return string
function M.here(level)
  local info = debug.getinfo(level + 2, "Sl")
  return tilde(info.source:sub(2)) .. ":" .. info.currentline
end

--- Map rows from a sourced core file (keymaps.lua, toggles/options.lua),
--- with the same rules as rows from specs.
---@param mode string|string[]
---@param lhs string
---@param rhs string|function
---@param opts? table vim.keymap.set options plus `set`, `owner` and
---  `_source` (the declaring line; the caller's by default)
function M.map(mode, lhs, rhs, opts)
  local row = vim.tbl_extend("force", { _source = M.here(1) }, opts or {}, { lhs, rhs })
  if kind_of(row) then
    -- A buffer row: mapped by apply(), with the rows from specs.
    row.mode = mode
    table.insert(core, row)
    return
  end
  for _, m in ipairs(list(mode)) do M.map_global(row, m) end
end

return M
