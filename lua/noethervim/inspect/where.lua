--- `:NoetherVim where <name>`: who set a key, an option, a command, a
--- plugin or a statusline segment, what NoetherVim did about a value of
--- yours there, and the line that changes it. A name that is several of these (`ai` is a key and
--- 'autoindent') gets a report for each.

local M = {}

local MODES = { "n", "x", "s", "o", "i", "c", "t" }

local function real(path)
  return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
end

local roots = {
  { "NoetherVim", real((debug.getinfo(1, "S").source:sub(2):gsub("/lua/noethervim/inspect/where%.lua$", ""))) },
  { "plugin", real(vim.fn.stdpath("data") .. "/lazy") },
  { "Neovim", vim.env.VIMRUNTIME and real(vim.env.VIMRUNTIME) or nil },
}

--- Who a file belongs to, and the file shortened for display.
---@param path string
---@return string who, string shown
local function owner_of(path)
  -- Neovim's own modules are compiled in, under a name that is no path.
  if vim.startswith(path, "vim/") then return "Neovim", path end
  local p = real(path)
  -- Your config directory through its symlinked entries too: a config that
  -- links `lua/` in from elsewhere keeps its files there.
  if require("noethervim.user_layer").in_config(p, true) then return "yours", vim.fn.fnamemodify(p, ":~") end
  for _, root in ipairs(roots) do
    if root[2] and vim.startswith(p, root[2] .. "/") then
      local rest = p:sub(#root[2] + 2)
      if root[1] == "plugin" then return "plugin " .. rest:match("^[^/]+"), vim.fn.fnamemodify(p, ":~") end
      return root[1], vim.fn.fnamemodify(p, ":~")
    end
  end
  -- A plugin lazy.nvim loads from a directory of its own (`dir`, `dev`).
  local plugin = require("noethervim.user_layer").plugin_of(p)
  if plugin then return "plugin " .. plugin, vim.fn.fnamemodify(p, ":~") end
  return "another source", vim.fn.fnamemodify(p, ":~")
end

local function is_init(path)
  return real(path) == real(vim.fn.stdpath("config") .. "/init.lua")
end

--- Where a NoetherVim row or write is, as `file:line`; with `plugin`'s name
--- after it for a row that belongs to one.
---@param rec noethervim.DefaultRecord
---@param lhs string
---@param mode string
---@return string
local function declared(rec, lhs, mode)
  local site = require("noethervim.inspect.source").site(rec.source, rec.plugin, lhs, mode)
  local where = site and site.line and (vim.fn.fnamemodify(site.file, ":~") .. ":" .. site.line) or rec.source
  return where .. (rec.plugin and (", " .. rec.plugin) or "")
end

--- Where a mapping was made: the file of its Lua callback, else its script.
---@param m table maparg() dict
---@return string who, string where
local function origin(m)
  if m.callback then
    local info = debug.getinfo(m.callback, "S")
    if info.source:sub(1, 1) == "@" then
      local who, shown = owner_of(info.source:sub(2))
      return who, shown .. ":" .. info.linedefined
    end
  end
  if m.sid and m.sid > 0 then
    local script = vim.fn.getscriptinfo({ sid = m.sid })[1]
    if script then
      local who, shown = owner_of(script.name)
      -- lazy.nvim configures plugins while init.lua runs, under its id.
      if is_init(script.name) then shown = shown .. ", or a plugin lazy.nvim set up from it" end
      return who, shown
    end
  end
  if m.sid == -8 then return "Neovim or Lua", "no file recorded" end
  return "unknown", "sid " .. tostring(m.sid)
end

local lazy_keys = require("noethervim.util").lazy_keys

---@param lines string[]
local function report(lines)
  local chunks = {}
  for i, line in ipairs(lines) do
    table.insert(chunks, { line .. (i < #lines and "\n" or "") })
  end
  vim.api.nvim_echo(chunks, true, {})
end

--- What is known about `lhs` in every mode it is mapped or was mapped in,
--- or nil when it is not a key anything maps.
---@param lhs string
---@return string[]?
function M.key(lhs)
  local default = require("noethervim.default")
  local id = vim.keycode(lhs)
  local lines = { lhs }
  for _, mode in ipairs(MODES) do
    local m = vim.fn.maparg(lhs, mode, false, true)
    local yielded = vim.tbl_filter(function(r)
      return r.kind == "map" and r.mode == mode and vim.keycode(r.name) == id
    end, default.yielded)
    local owned = default.owned.map[mode .. " " .. id]
    local specs = lazy_keys(lhs, mode)
    local ts = require("noethervim.keymaps.rows").ts_rows_on(lhs, mode, vim.api.nvim_get_current_buf())
    if not vim.tbl_isempty(m) or owned or #yielded > 0 or #specs > 0 or #ts > 0 then
      local active = "(nothing)"
      local who = nil
      -- A NoetherVim mapping carries NoetherVim's script id; one made over
      -- it later (yours) does not.
      local ours = owned and m.buffer == 0 and default.class(m.sid) == "distro"
      if not vim.tbl_isempty(m) then
        local where
        who, where = origin(m)
        if ours then
          who = "NoetherVim"
          where = declared(owned, lhs, mode)
        elseif m.buffer == 1 and default.class(m.sid) == "distro" then
          local source = require("noethervim.keymaps.rows").buffer_source(vim.api.nvim_get_current_buf(), mode, lhs)
          if source then who, where = "NoetherVim", declared({ source = source }, lhs, mode) end
        end
        active = ("%s: %s%s%s"):format(who, where,
          m.desc and m.desc ~= "" and (' "' .. m.desc .. '"') or "",
          m.buffer == 1 and " (this buffer only)" or "")
      end
      table.insert(lines, ("  %s  active   %s"):format(mode, active))
      -- A text object exists only where one of the buffer's languages has
      -- the object.
      for _, t in ipairs(ts) do
        if not t.defined then
          local ts_list = t.row.ts
          if type(ts_list) ~= "table" then ts_list = { ts_list } end
          local capture = table.concat(ts_list, " or ")
          local none = #t.langs == 1 and (t.langs[1] .. " does not")
            or ("none of " .. table.concat(t.langs, ", ") .. " does")
          table.insert(lines, ('     here     NoetherVim maps it where the language defines %s; %s (%s"%s")')
            :format(capture, none, t.source .. " ", t.row.desc or ""))
        end
      end
      if ours and owned.verb then
        local engine, from = require("noethervim.pick").serving(owned.verb)
        table.insert(lines, ("     verb     %s, served by %s (route: %s; see :NoetherVim where %s)")
          :format(owned.verb, engine, from, owned.verb))
      end
      if owned and m.buffer == 1 then
        table.insert(lines, ("     global   NoetherVim, %s%s, in every other buffer"):format(
          declared(owned, lhs, mode), owned.desc and (' "' .. owned.desc .. '"') or ""))
      elseif owned and not ours then
        table.insert(lines, ("     %s NoetherVim, %s%s, %s"):format(who and "replaced" or "deleted ",
          declared(owned, lhs, mode), owned.desc and (' "' .. owned.desc .. '"') or "",
          who and "by a mapping made later" or "by a `keymap.del` or `:unmap` that ran later"))
        if not who then
          table.insert(lines, "     undo     remove that line and restart, and NoetherVim's comes back")
        end
      end
      for _, r in ipairs(yielded) do
        table.insert(lines, ("     %s  NoetherVim, %s%s%s: %s"):format(
          r.off and "off    " or "yielded",
          "", declared(r, lhs, mode), r.desc and (' "' .. r.desc .. '"') or "",
          r.off and ("skipped: " .. r.by)
            or ("skipped because yours was there first" .. (r.by and (" (" .. r.by .. ")") or ""))))
        if r.off and r.by:find("false } on", 1, true) then
          table.insert(lines, "     undo     remove that `{ lhs, false }` from your spec for "
            .. (r.plugin or "the plugin") .. " and restart")
        elseif r.off and r.by:find("set `", 1, true) then
          table.insert(lines, "     undo     remove the set from `keymaps` in lua/config.lua and restart")
        end
      end
      for _, s in ipairs(specs) do
        local url = s.plugin[1] or s.plugin.name
        local note = s.key.desc and (' "' .. s.key.desc .. '"') or ""
        table.insert(lines, ("     lazy     %s declares it in `keys`%s"):format(s.plugin.name, note))
        table.insert(lines, "     change   lazy maps it again whenever " .. s.plugin.name
          .. " loads, so a change in lua/keymaps.lua does not hold; in lua/plugins/ write")
        table.insert(lines, ('                { "%s", keys = { { "%s", <your rhs> } } }   to replace it'):format(url, lhs))
        table.insert(lines, ('                { "%s", keys = { { "%s", false } } }   to remove it'):format(url, lhs))
      end
      if (#yielded > 0 or (owned and not ours)) and who == "yours" then
        table.insert(lines, "     undo     remove your mapping and restart, and NoetherVim's comes back")
      end
    end
  end
  if #lines == 1 then return nil end
  return lines
end

--- Who set the value behind script id `sid`, for a report line.
---@param sid integer
---@return string
local function setter(sid)
  local default = require("noethervim.default")
  if sid == 0 then return "Neovim's default" end
  local class = default.class(sid)
  if class == "none" then return "Lua, with no file recorded" end
  if class == "distro" then return "NoetherVim: " .. default.describe(sid) end
  if class == "runtime" then return "Neovim: " .. default.describe(sid) end
  local info = sid > 0 and vim.fn.getscriptinfo({ sid = sid })[1]
  if not info then return default.describe(sid) end
  if is_init(info.name) then
    return "init.lua: yours, or a plugin lazy.nvim set up from it"
  end
  local who, shown = owner_of(info.name)
  return who .. ": " .. shown
end

local function value(v)
  return type(v) == "string" and ("%q"):format(v) or tostring(v)
end

--- What is known about option `name` here, or nil when it is not one.
---@param name string
---@return string[]?
function M.option(name)
  local ok, info = pcall(vim.api.nvim_get_option_info2, name, {})
  if not ok then return nil end
  name = info.name
  local default = require("noethervim.default")
  local profiles = require("noethervim.profiles")
  local buf = vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  local here = info.scope == "buf" and ("buffer " .. buf) or info.scope == "win"
    and ("window " .. vim.api.nvim_get_current_win()) or nil
  local lines = { ("%s  (option%s)"):format(name, here and (", " .. here .. (ft ~= "" and (", " .. ft) or "")) or "") }

  local global = vim.api.nvim_get_option_info2(name, { scope = "global" })
  local gby = setter(global.last_set_sid)
  local owned = default.owned.o[name]
  if owned and default.class(global.last_set_sid) == "distro" then
    -- A late write carries the broker's id; the record has the real site.
    gby = "NoetherVim: " .. owned.source .. (owned.plugin and (", when " .. owned.plugin .. " loaded") or "")
  end
  table.insert(lines, ("  global   %s  %s"):format(
    value(vim.api.nvim_get_option_value(name, { scope = "global" })), gby))
  local class = profiles.of(buf)
  local managed = class and vim.tbl_contains(profiles.MANAGED, name)
  if here then
    local scope = info.scope == "buf" and { buf = buf } or { win = vim.api.nvim_get_current_win() }
    local l = vim.api.nvim_get_option_info2(name, scope)
    local by = setter(l.last_set_sid)
    if managed and default.class(l.last_set_sid) == "distro" then by = "NoetherVim: the " .. class .. " profile" end
    table.insert(lines, ("  here     %s  %s"):format(value(vim.api.nvim_get_option_value(name, scope)), by))
    local claim = default.claims(buf)[name]
    if managed and claim then
      table.insert(lines, ("  profile  the %s profile leaves it alone in this buffer: yours (%s)"):format(class, claim))
    end
  end
  for _, r in ipairs(default.yielded) do
    if r.kind == "o" and r.name == name then
      table.insert(lines, ("  yielded  NoetherVim, %s%s: skipped because yours was there first (%s)"):format(
        r.plugin and (r.plugin .. ", ") or "", r.source, r.by or "?"))
    end
  end

  local current = here and vim.api.nvim_get_option_value(name, info.scope == "buf" and { buf = buf } or {})
    or vim.api.nvim_get_option_value(name, { scope = "global" })
  table.insert(lines, ("  change   everywhere: lua/options.lua   vim.o.%s = %s"):format(name, value(current)))
  if here and ft ~= "" then
    table.insert(lines, ("           %s only: after/ftplugin/%s.lua   vim.opt_local.%s = %s"):format(
      ft, ft, name, value(current)))
    if class == "writing" and (name == "wrap" or name == "linebreak") then
      table.insert(lines, "           prose wraps whatever your global says; set it per filetype instead")
    end
  end
  return lines
end

--- Where a Lua function was defined, as (who, "file:line").
local function defined(fn)
  local info = debug.getinfo(fn, "S")
  if info.source:sub(1, 1) ~= "@" then return nil end
  local who, shown = owner_of(info.source:sub(2))
  return who, shown .. ":" .. info.linedefined, info.source:sub(2)
end

--- The lazy.nvim plugin a `cmd` trigger named `name` loads, if any.
local function cmd_trigger(name)
  for _, plugin in pairs(require("lazy.core.config").plugins) do
    if plugin._.handlers and plugin._.handlers.cmd and plugin._.handlers.cmd[name] then return plugin end
  end
end

--- What is known about user command `name`, or nil when there is none.
---@param name string
---@return string[]?
function M.command(name)
  name = name:gsub("^:", "")
  local default = require("noethervim.default")
  local local_cmd = vim.api.nvim_buf_get_commands(0, {})[name]
  local cmd = local_cmd or vim.api.nvim_get_commands({})[name]
  local owned = default.owned.command[name]
  local yielded = vim.tbl_filter(function(r) return r.kind == "command" and r.name == name end, default.yielded)
  if not cmd and not owned and #yielded == 0 then return nil end
  local lines = { (":%s  (command)"):format(name) }
  local who
  if cmd then
    local where, file
    if type(cmd.callback) == "function" then who, where, file = defined(cmd.callback) end
    local trigger = cmd_trigger(name)
    if file and file:find("/lazy/core/handler/", 1, true) and trigger then
      who = "plugin " .. trigger.name
      table.insert(lines, ("  active   lazy.nvim: loads %s on first use"):format(trigger.name))
    else
      if not who then who, where = setter(cmd.script_id), nil end
      table.insert(lines, ("  active   %s%s%s"):format(who, where and (": " .. where) or "",
        local_cmd and " (this buffer only)" or ""))
    end
  end
  for _, r in ipairs(yielded) do
    table.insert(lines, ("  yielded  NoetherVim, %s%s: skipped because yours was there first (%s)"):format(
      r.plugin and (r.plugin .. ", ") or "", r.source, r.by or "?"))
  end
  if who == "yours" and #yielded > 0 then
    table.insert(lines, "  undo     remove yours and restart, and NoetherVim's comes back")
  elseif who == "NoetherVim" then
    table.insert(lines, ("  change   a :%s of yours in after/plugin/ replaces it; "
      .. "vim.api.nvim_del_user_command(%q) there removes it"):format(name, name))
  elseif who and who:find("^plugin ") then
    table.insert(lines, ("  change   it is %s's: see its docs, or switch the plugin off (:NoetherVim where %s)"):format(
      who:sub(8), who:sub(8)))
  end
  return lines
end

--- The lazy.nvim plugin `name` names: its name, its `owner/repo`, or its
--- name without a `.nvim`/`.vim`/`.lua` suffix, ignoring case.
---@return table? plugin, boolean? disabled
local function find_plugin(name)
  local config = require("lazy.core.config")
  local want = name:lower()
  for _, set in ipairs({ { config.plugins, false }, { config.spec.disabled or {}, true } }) do
    for pname, plugin in pairs(set[1]) do
      local bare = pname:lower():gsub("%.nvim$", ""):gsub("%.vim$", ""):gsub("%.lua$", "")
      if pname:lower() == want or (plugin[1] or ""):lower() == want or bare == want then
        return plugin, set[2]
      end
    end
  end
end

--- The spec files that declare `plugin`: NoetherVim's, enabled bundles',
--- and yours.
local function spec_files(plugin)
  local files = require("noethervim.inspect.source").plugin_spec_files()[plugin.name] or {}
  local modules = {}
  for _, mod in ipairs(require("lazy.core.config").spec.modules or {}) do modules[mod] = true end
  return vim.tbl_filter(function(file)
    local bundle = file:match("lua/(noethervim/bundles/.+)%.lua$")
    return not bundle or modules[bundle:gsub("/", ".")]
  end, files)
end

--- When a `config` that is neither NoetherVim's nor a plugin's own replaces
--- one NoetherVim's specs give `plugin`: both functions' places. lazy keeps
--- only the last `config`, so what NoetherVim's set up does not run.
---@param plugin table lazy.nvim plugin
---@return { yours: string, distro: string }?
function M.replaced_config(plugin)
  local function place(fn)
    local info = debug.getinfo(fn, "S")
    if info.source:sub(1, 1) ~= "@" then return nil end
    local who, shown = owner_of(info.source:sub(2))
    return who, shown .. ":" .. info.linedefined
  end
  if type(plugin.config) ~= "function" then return nil end
  local who, yours = place(plugin.config)
  if not who or who == "NoetherVim" or who:find("^plugin ") then return nil end
  for _, frag in pairs(require("lazy.core.config").spec.meta.fragments.fragments) do
    if frag.name == plugin.name and type(frag.spec.config) == "function" then
      local by, distro = place(frag.spec.config)
      if by == "NoetherVim" then return { yours = yours, distro = distro } end
    end
  end
end

--- What is known about lazy.nvim plugin `name`, or nil when there is none.
---@param name string
---@return string[]?
function M.plugin(name)
  local plugin, disabled = find_plugin(name)
  if not plugin then return nil end
  -- From the url: a bare-name fragment merged last becomes the plugin's [1].
  local url = plugin.url and plugin.url:match("github%.com/([^/]+/[^/]-)%.git$")
    or plugin.url and plugin.url:match("github%.com/([^/]+/[^/]+)$")
    or plugin[1] or plugin.dir or plugin.name
  local lines = { ("%s  (plugin %s)"):format(plugin.name, url) }
  if plugin.name == "NoetherVim" then
    table.insert(lines, "  host     the distribution itself: each plugin spec hands it its keys,")
    table.insert(lines, "           globals and startup code, and they go when that plugin is off")
    return lines
  end
  if disabled then
    table.insert(lines, "  off      enabled = false, so nothing NoetherVim attaches to it is set up either")
  elseif plugin._.cond == false then
    table.insert(lines, "  off      cond is false: installed, never loaded")
  elseif plugin._.loaded then
    local why = {}
    for k, v in pairs(plugin._.loaded) do
      if k ~= "time" then table.insert(why, k .. " " .. tostring(v)) end
    end
    table.sort(why)
    table.insert(lines, ("  loaded   by %s, in %.1f ms"):format(table.concat(why, ", "),
      (plugin._.loaded.time or 0) / 1e6))
  else
    local on = {}
    for _, kind in ipairs({ "event", "ft", "cmd", "keys" }) do
      local h = plugin._.handlers and plugin._.handlers[kind]
      if h and next(h) then
        local ids = vim.tbl_keys(h)
        table.sort(ids)
        table.insert(on, kind .. " " .. table.concat(ids, " "))
      end
    end
    table.insert(lines, "  waiting  loads on " .. (#on > 0 and table.concat(on, "; ") or "require() or a plugin that needs it"))
  end
  for _, file in ipairs(disabled and {} or spec_files(plugin)) do
    local who, shown = owner_of(file)
    table.insert(lines, ("  spec     %s: %s"):format(who, shown))
  end
  local replaced = not disabled and M.replaced_config(plugin)
  if replaced then
    table.insert(lines, ("  config   yours, %s, replaces NoetherVim's at %s, so what that"):format(replaced.yours, replaced.distro))
    table.insert(lines, "           set up does not run; change settings through `opts` instead")
  end

  local default = require("noethervim.default")
  local rows, seen, off = 0, {}, 0
  for _, rec in pairs(default.owned.map) do
    if rec.plugin == plugin.name and not seen[rec] then seen[rec], rows = true, rows + 1 end
  end
  for _, rec in ipairs(default.yielded) do
    if rec.kind == "map" and rec.plugin == plugin.name then off = off + 1 end
  end
  if rows + off > 0 then
    table.insert(lines, ("  keys     %d NoetherVim key%s mapped%s; :NoetherVim diff keymaps lists them"):format(
      rows, rows == 1 and "" or "s", off > 0 and (", " .. off .. " off or yours") or ""))
  end
  -- No dots: lazy imports lua/plugins/<file> as a module name.
  local short = plugin.name:gsub("%.nvim$", ""):gsub("%.lua$", ""):gsub("%.", "-")
  if disabled then
    table.insert(lines, "  undo     remove `enabled = false` from your spec for it and restart")
  else
    table.insert(lines, ("  off      lua/plugins/%s.lua   { %q, enabled = false }"):format(short, url))
  end
  return lines
end

--- What is known about statusline segment or core block `name`, or nil
--- when it is neither.
---@param name string
---@return string[]?
function M.segment(name)
  local sl = require("noethervim.statusline")
  local seg = sl.segment(name)
  local core = vim.tbl_contains(sl.CORE.left, name) or vim.tbl_contains(sl.CORE.right, name)
  if not seg and not core and not sl.errors[name] then return nil end
  local lines = { ("%s  (statusline %s)"):format(name, core and "block" or "segment") }
  if seg then
    local who, where = defined(seg.provider)
    table.insert(lines, ("  from     %s%s"):format(who or "?", where and (": " .. where) or ""))
    local place = seg.place or {}
    table.insert(lines, ("  place    %s side%s"):format(place.side or "right",
      place.after and (", after " .. place.after) or ", at its start"))
  end
  if sl.errors[name] then
    table.insert(lines, "  off      raised an error, so it is off until restart: " .. sl.errors[name])
  else
    local text = seg and sl.text(name) or ""
    table.insert(lines, ("  now      %s%s"):format(sl.shown(name) and "shown" or "hidden",
      seg and (text ~= "" and (': "' .. text .. '"') or ", nothing to show here") or ""))
  end
  table.insert(lines, ("  change   lua/config.lua   statusline = { layout = { [%q] = false } }"):format(name))
  table.insert(lines, "           false hides it, true shows it from the start"
    .. (seg and ', { after = "git" } moves it' or ""))
  return lines
end

--- What serves picker verb `name`, and the keys that open it, or nil when
--- `name` is not a verb.
---@param name string
---@return string[]?
function M.verb(name)
  local pick = require("noethervim.pick")
  if not vim.tbl_contains(pick.VERBS, name) then return nil end
  local engines = pick.engines()
  local serves = {}
  for engine, verbs in pairs(engines) do
    if verbs[name] then table.insert(serves, engine) end
  end
  table.sort(serves)
  local lines = { ("%s  (picker verb)"):format(name) }
  if name == "resume" then
    table.insert(lines, "  served   by the engine that served last")
  else
    local engine, from = pick.serving(name)
    local note = ""
    if not (engines[engine] and engines[engine][name]) then
      note = (engines.snacks or {})[name] and (", which does not serve it, so snacks does")
        or ", which does not serve it, and nothing else does"
    end
    table.insert(lines, ("  served   %s (route: %s)%s"):format(engine, from, note))
  end
  table.insert(lines, "  engines  " .. (#serves > 0 and table.concat(serves, ", ") or "none"))
  local keys = {}
  for _, row in ipairs(require("noethervim")._host.rows or {}) do
    if row.verb == name then
      local ft = row.ft and (type(row.ft) == "table" and table.concat(row.ft, ",") or row.ft)
      table.insert(keys, row[1] .. (ft and (" (" .. ft .. ")") or ""))
    end
  end
  if #keys > 0 then table.insert(lines, "  keys     " .. table.concat(keys, "  ")) end
  table.insert(lines, ('  change   lua/config.lua   pick = { route = { %s = "<engine>" } }'):format(name))
  return lines
end

--- Print every report `name` has: as a key, an option, a command, a plugin,
--- a statusline segment, a picker verb.
---@param name? string
function M.run(name)
  if not name or name == "" then
    vim.notify("usage: :NoetherVim where <key|option|command|plugin|segment|verb>", vim.log.levels.WARN)
    return
  end
  local out = {}
  for _, of in ipairs({ M.key, M.option, M.command, M.plugin, M.segment, M.verb }) do
    local section = of(name)
    if section then
      if #out > 0 then table.insert(out, "") end
      vim.list_extend(out, section)
    end
  end
  -- Said when only an option answered: `gd` is also 'gdefault', and typed
  -- after a key it means the key.
  if #out > 0 and #name > 1 and not M.key(name) and vim.fn.exists("&" .. name) == 1
      and vim.api.nvim_get_option_info2(name, {}).name ~= name then
    table.insert(out, 1, "")
    table.insert(out, 1, name .. "\n  as a key, not mapped here, in any mode")
  end
  if #out == 0 then
    out = { name, "  not a key, option, command, plugin, statusline segment or picker verb anything set up" }
  end
  report(out)
end

return M
