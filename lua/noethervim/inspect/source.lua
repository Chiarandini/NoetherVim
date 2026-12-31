--- Keymap source attribution and navigation.
---
--- Answers two questions about a `(mode, lhs)` pair:
---   1. Which file and line define it? (`M.locate`; `M.owner_file` for the
---      file alone, cheap enough to ask for every key in a list)
---   2. Take me there. (`M.jump`)
---
--- `M.locate` asks, in order:
---
---   1. The record of a row or of a write NoetherVim made, which names its
---      line. A row whose right-hand side is a string has no line of its
---      own: it is looked for in the spec files of the plugin it belongs to.
---   2. The script id Neovim keeps for a mapping made while a NoetherVim
---      file or one of yours was being sourced.
---   3. The spec file whose lazy.nvim `keys` declare it (`keymap_sources`).
---   4. The file of its Lua callback.
---   5. For a plugin's own mapping, the spec file that installs the plugin.
---   6. The files under your config's lua/, read for the key.
---
--- `find_lhs_line` finds the line in a file by its text, in any of the ways
--- a key can be written.

local M = {}

local forms = require("noethervim.inspect.forms")

--- The modes to ask about for `mode`: `v` is Visual and Select together.
---@param mode string
---@return string[]
local function modes_of(mode)
  return mode == "v" and { "x", "s" } or { mode }
end

--- The line in one of `plugin`'s spec files that declares `lhs`; without
--- one, the line of the first of them that names the plugin.
---@param plugin string lazy.nvim name
---@param lhs string
---@param mode? string
---@param file_only? boolean
---@return { file: string, line?: integer }?
local function in_spec(plugin, lhs, mode, file_only)
  local files = M.plugin_spec_files()[plugin] or {}
  if file_only and #files == 1 then return { file = files[1] } end
  for _, file in ipairs(files) do
    local line = M.find_lhs_line(M.file_lines(file) or {}, lhs, mode, true)
    if line > 0 then return { file = file, line = line } end
  end
  if not files[1] then return nil end
  local quoted = "[\"'][^\"']*" .. vim.pesc(plugin) .. "[\"']"
  for i, line in ipairs(M.file_lines(files[1]) or {}) do
    if not line:match("^%s*%-%-") and line:find(quoted) then return { file = files[1], line = i } end
  end
  return { file = files[1] }
end

--- The file and line a recorded source stands for. A row with a string
--- right-hand side has no line of its own, and is found by its text in the
--- spec files of the plugin it belongs to.
---@param source string a record's `source`, or `rows.buffer_source()`
---@param plugin? string the plugin the row belongs to
---@param lhs string
---@param mode? string
---@param file_only? boolean leave out `line`, which takes reading the file
---@return { file: string, line?: integer }?
function M.site(source, plugin, lhs, mode, file_only)
  local file, line = source:match("^(.+):(%d+)$")
  if file then
    file = vim.fn.expand(file)
    if file_only and vim.uv.fs_stat(file) then return { file = file } end
    local lines, at = M.file_lines(file), tonumber(line)
    if lines and at then
      -- A row made by a helper records the helper's function: the line in the
      -- same file that names the key says more, unless it is only the key's
      -- which-key label.
      if M.find_lhs_line({ lines[at] }, lhs, mode, true) == 0 then
        local named = M.find_lhs_line(lines, lhs, mode, true)
        if named > 0 and not lines[named]:find("icon%s*=%s*{") then at = named end
      end
      return { file = file, line = at }
    end
  end
  return in_spec(plugin or source:match("^(.+)'s row$") or "NoetherVim", lhs, mode, file_only)
end

--- Where a global mapping was made, when that is known without reading a
--- callback: a row or a write through noethervim.default records its source;
--- a mapping made while a NoetherVim file or one of yours was being sourced
--- carries that file's script id.
---@param mode string
---@param resolved_lhs string
---@param file_only? boolean
---@return { file: string, line?: integer }?
function M.lookup(mode, resolved_lhs, file_only)
  local default = require("noethervim.default")
  for _, md in ipairs(modes_of(mode)) do
    local m = vim.fn.maparg(resolved_lhs, md, false, true)
    local live = not vim.tbl_isempty(m) and m.buffer == 0
    -- NoetherVim's record describes the mapping only while it is still the
    -- one in place: a mapping of yours made over it is what to show.
    local rec = default.owned.map[md .. " " .. vim.keycode(resolved_lhs)]
    if rec and rec.source and (not live or default.class(m.sid) == "distro") then
      -- Its script id is that of the file that applies rows, never the answer.
      return M.site(rec.source, rec.plugin, resolved_lhs, md, file_only)
    end
    if live and (m.sid or 0) > 0 then
      local info = vim.fn.getscriptinfo({ sid = m.sid })[1]
      if info and (default.class(m.sid) == "distro" or require("noethervim.user_layer").is_yours(m.sid)) then
        return { file = info.name, line = (m.lnum or 0) > 0 and m.lnum or nil }
      end
    end
  end
end

-- ── Classification ───────────────────────────────────────────────

--- Compare two keymap snapshots for equality.
--- Callback functions from nvim_get_keymap get new references on each
--- call, so identity comparison fails for Neovim defaults. When both
--- have callbacks and the same rhs, fall back to comparing `desc`: two
--- distinct Lua mappings on the same lhs (e.g. Neovim's `:cnext` default
--- versus the trouble bundle's quickfix/Trouble wrapper) are otherwise
--- indistinguishable and would be silently filtered as "unchanged".
function M.same_mapping(a, b)
  if a.rhs ~= b.rhs then return false end
  if a.callback == b.callback then return true end
  if a.callback and b.callback then return (a.desc or "") == (b.desc or "") end
  return false
end

--- Is this keymap a Neovim built-in default? Two signals: a callback
--- defined somewhere in the Neovim runtime (`vim/_core/defaults.lua` and
--- friends), or a desc following the `:help <X>-default` convention used
--- by rhs-only builtins like `&`, `Y`, `<C-L>`.
---
--- Needed in addition to the baseline snapshot because a chunk of the
--- 0.12 defaults register lazily, after `noethervim.setup()` has already
--- taken its baseline.
---
--- Deliberately does NOT test `km.sid < 0`: the negative script-id range
--- is a set of sentinels, and the one these keymaps carry is `SID_LUA`
--- (-8), meaning "set from Lua" -- true of every Lua keymap in the
--- config, not just Neovim's own.
---@param km table  A keymap as returned by nvim_get_keymap
function M.is_nvim_default(km)
  local file = M.callback_file(km.callback)
  if file then
    -- Runtime Lua modules are loaded with a bare chunkname (`vim/_core/
    -- defaults`, no directory, no extension), so an absolute-path test
    -- alone misses them. Both spellings are checked.
    if file:match("^vim[/%.]") then return true end
    local rt = vim.env.VIMRUNTIME
    if rt and rt ~= "" and vim.startswith(vim.fs.normalize(file), vim.fs.normalize(rt)) then
      return true
    end
  end
  if km.desc and km.desc:match("^:help .+%-default$") then return true end
  return false
end

--- Is this keymap a lazy.nvim loading stub rather than a real definition?
--- Lazy installs one for every `keys = { ... }` spec entry; its callback
--- lives in lazy's own handler, so callback introspection would attribute
--- the key to lazy.nvim instead of the spec file that declared it.
---@param km? table  A keymap as returned by nvim_get_keymap
function M.is_lazy_stub(km)
  if not km then return false end
  local file = M.callback_file(km.callback)
  return file ~= nil and file:find("lazy/core/handler", 1, true) ~= nil
end

--- Return the Lua source file that defines `callback`, or nil.
function M.callback_file(callback)
  if type(callback) ~= "function" then return nil end
  local info = debug.getinfo(callback, "S")
  if not info or not info.source then return nil end
  local src = info.source
  if src:sub(1, 1) == "@" then src = src:sub(2) end
  if src == "" or src:match("^%[") then return nil end
  return src
end

-- ── Origin (which part of the config owns this key) ──────────────

local function distro_root()
  if vim.g.noethervim_dev then return vim.fn.expand(vim.g.noethervim_dev) end
  local init = vim.api.nvim_get_runtime_file("lua/noethervim/init.lua", false)[1]
  return init and vim.fn.fnamemodify(init, ":h:h:h") or nil
end

--- Map an absolute path to a short origin label, or nil when the path is
--- outside the distro and user trees (third-party plugin, Neovim runtime).
---
--- Bundle files yield their own stem so a user can tell at a glance which
--- opt-in bundle a key came from; everything else in the distro is "core".
---@param path? string
---@return string? origin  bundle stem, "core", "user", or nil
function M.origin_of_file(path)
  if not path or path == "" then return nil end
  local p = vim.fs.normalize(path)
  local bundle = p:match("/lua/noethervim/bundles/[^/]+/([^/]+)%.lua$")
  if bundle then return bundle end
  local root = distro_root()
  if root and vim.startswith(p, vim.fs.normalize(root)) then return "core" end
  -- Anywhere in your config directory but init.lua, whose script id the
  -- plugins lazy.nvim sets up at startup share.
  if require("noethervim.user_layer").in_config(p) then return "user" end
  return nil
end

--- Name of the lazy plugin whose tree contains `path`, or nil.
--- In a released install NoetherVim itself lives under the lazy root, so
--- a plain "is it under lazy/" test would call the distro a third-party
--- plugin; `origin_of_file` is consulted first to rule that out.
---@param path? string
---@return string? plugin_name
function M.plugin_of_file(path)
  if not path or path == "" then return nil end
  if M.origin_of_file(path) then return nil end
  local p = vim.fs.normalize(path)
  local root = vim.fs.normalize(vim.fn.stdpath("data") .. "/lazy") .. "/"
  if not vim.startswith(p, root) then return nil end
  local name = p:sub(#root + 1):match("^([^/]+)")
  -- lazy.nvim is the loader, never the answer to "who defines this key".
  if name == "lazy.nvim" then return nil end
  return name
end

--- Name the plugin behind a `<Plug>`-based rhs, or nil.
---
--- Rescues rhs-only plugin keymaps, which have no callback to introspect
--- and so leave the file-based cascade with nothing to go on. Their rhs
--- almost always names the plugin: nvim-surround maps `<C-g>s` to
--- `<Plug>(nvim-surround-insert)`. The payload is matched against lazy's
--- plugin names, longest first so `nvim-surround` beats a shorter plugin
--- that happens to share a prefix.
---@param rhs? string
---@return string? plugin_name
function M.plugin_from_rhs(rhs)
  if not rhs or rhs == "" then return nil end
  local payload = rhs:match("<[Pp]lug>%((.-)%)") or rhs:match("<[Pp]lug>([%w_%-%.]+)")
  if not payload then return nil end
  payload = payload:lower()
  local ok, lazy_cfg = pcall(require, "lazy.core.config")
  if not ok or not lazy_cfg.plugins then return nil end
  local best
  for name in pairs(lazy_cfg.plugins) do
    for _, stem in ipairs({ name, (name:gsub("%.nvim$", "")), (name:gsub("^vim%-", "")) }) do
      if stem ~= "" and vim.startswith(payload, stem:lower())
         and (not best or #stem > #best.stem) then
        best = { name = name, stem = stem }
      end
    end
  end
  return best and best.name or nil
end

--- Best-effort owning file for a keymap, without opening any buffer.
--- Consults `M.lookup`, then the lazy spec hint, then the callback. Called
--- once per keymap while building a picker, so it asks for no line.
---@param mode string
---@param lhs string
---@param opts? { source?: string, callback?: function }
---@return string? path
function M.owner_file(mode, lhs, opts)
  opts = opts or {}
  local entry = M.lookup(mode, lhs, true)
  if entry and entry.file ~= "" then return entry.file end
  if opts.source then return opts.source end
  local file = M.callback_file(opts.callback)
  -- A lazy loading stub points at lazy.nvim, which tells us nothing about
  -- who declared the key. Better to report "unknown" than to blame lazy.
  if file and file:find("lazy/core/handler", 1, true) then return nil end
  return file
end

-- ── Source-line location ─────────────────────────────────────────

--- Mode synonyms used so source-attribution tolerates the asymmetric
--- vim mode model: `:vmap` registers in both Visual and Select, `:xmap`
--- only Visual, `:smap` only Select. So when looking for an
--- API-reported `s`-mode keymap, a `vim.keymap.set("v", ...)` line is
--- a valid source.
local MODE_GROUPS = {
  n = { "n" },
  i = { "i" },
  c = { "c" },
  t = { "t" },
  o = { "o" },
  v = { "v", "x" },
  x = { "v", "x" },
  s = { "v", "s" },
}
local VIMSCRIPT_PREFIXES = {
  n = { "nnoremap", "nmap" },
  i = { "inoremap", "imap" },
  v = { "vnoremap", "vmap", "xnoremap", "xmap" },
  x = { "xnoremap", "xmap", "vnoremap", "vmap" },
  s = { "snoremap", "smap", "vnoremap", "vmap" },
  o = { "onoremap", "omap" },
  c = { "cnoremap", "cmap" },
  t = { "tnoremap", "tmap" },
}

--- Does `line` look compatible with `mode` (or be mode-agnostic)?
--- A line is rejected only when it carries explicit conflicting mode
--- evidence -- a vimscript prefix in another mode, a `vim.keymap.set`
--- whose first arg names a different mode, or a `mode = "x"` field
--- inside a lazy `{ "<lhs>", ..., mode = "x" }` entry.
local function line_mode_ok(line, mode, lhs)
  if not mode then return true end
  -- `<Plug>` mappings are plugin-internal handles that frequently get
  -- registered in unexpected mode combinations; trying to filter them
  -- by mode produces false negatives. Skip the mode check entirely.
  if lhs and lhs:find("<[Pp]lug>", 1, false) then return true end
  for k, prefixes in pairs(VIMSCRIPT_PREFIXES) do
    for _, p in ipairs(prefixes) do
      if line:match("^%s*" .. p .. "%s") or line:match("^%s*" .. p .. "!%s") then
        return MODE_GROUPS[mode] and vim.tbl_contains(MODE_GROUPS[mode], k)
      end
    end
  end
  local first = line:match("vim%.keymap%.set%s*%(%s*({[^}]+})")
  if first then
    local accept = MODE_GROUPS[mode] or { mode }
    for _, m in ipairs(accept) do
      if first:find('"' .. m .. '"', 1, true) or first:find("'" .. m .. "'", 1, true) then
        return true
      end
    end
    return false
  end
  first = line:match("vim%.keymap%.set%s*%(%s*[\"']([^\"']+)[\"']")
  if first then
    local accept = MODE_GROUPS[mode] or { mode }
    return vim.tbl_contains(accept, first)
  end
  local mode_attr = line:match('mode%s*=%s*"([^"]+)"')
                 or line:match("mode%s*=%s*'([^']+)'")
  if mode_attr then
    local accept = MODE_GROUPS[mode] or { mode }
    return vim.tbl_contains(accept, mode_attr)
  end
  -- Table-form lazy `mode = { "n", "v" }`. Accept iff at least one
  -- listed mode is compatible with the lookup mode.
  local mode_table = line:match("mode%s*=%s*({[^}]+})")
  if mode_table then
    local accept = MODE_GROUPS[mode] or { mode }
    for entry in mode_table:gmatch('"([^"]+)"') do
      if vim.tbl_contains(accept, entry) then return true end
    end
    for entry in mode_table:gmatch("'([^']+)'") do
      if vim.tbl_contains(accept, entry) then return true end
    end
    return false
  end
  return true
end

--- Reject quoted-string matches that look like keymap lhs syntactically
--- but are actually something else. Two patterns covered:
---
---   1. Lua hash-key assignment `["X"] = ...` -- common in plugin
---      config tables (`task-runner` and `snacks` use these to disable
---      defaults or define plugin-internal mappings).
---   2. The mode argument of `vim.keymap.set` -- when looking up an
---      `n`-mode `v` keymap, the line `vim.keymap.set({"n","v"}, ...)`
---      contains a quoted `"v"` that is the *mode*, not the lhs.
---
--- `match_pos` and `match_end` are 1-indexed and refer to the bounds of
--- the matched quoted string (including the quote characters).
local function should_reject_match(line, match_pos, match_end)
  -- Lua hash-key: `[<match>] = ...`
  if match_pos > 1 and line:sub(match_pos - 1, match_pos - 1) == "[" then
    local rest = line:sub(match_end + 1)
    if rest:match("^%s*%]%s*=") then return true end
  end
  -- Mode-arg of vim.keymap.set / nvim_set_keymap: walk forward from the
  -- call's opening paren and check whether `match_pos` is still inside
  -- the first argument (no top-level comma seen yet).
  local prefix = line:sub(1, match_pos - 1)
  local set_pos
  for p in prefix:gmatch("()vim%.keymap%.set%s*%(") do set_pos = p end
  if not set_pos then
    for p in prefix:gmatch("()nvim_set_keymap%s*%(") do set_pos = p end
  end
  if set_pos then
    local paren = line:find("%(", set_pos, false)
    if paren then
      local depth = 0
      for i = paren + 1, match_pos - 1 do
        local c = line:sub(i, i)
        if c == "{" then depth = depth + 1
        elseif c == "}" then depth = depth - 1
        elseif c == "," and depth == 0 then
          return false  -- past first arg, match is in lhs/rhs/opts
        end
      end
      return true  -- still inside first arg = mode argument
    end
  end
  -- Lazy keys mode-table: `{ "<lhs>", fn, mode = { "n", "v" }, ... }`.
  -- The `"n"` and `"v"` here are the mode list, not the lhs. Detect by
  -- finding `mode%s*=%s*{` before the match and checking that we are
  -- still inside that brace.
  local mode_pos
  for p in prefix:gmatch("()mode%s*=%s*{") do mode_pos = p end
  if mode_pos then
    local brace = line:find("{", mode_pos, false)
    if brace then
      local depth = 1
      for i = brace + 1, match_pos - 1 do
        local c = line:sub(i, i)
        if c == "{" then depth = depth + 1
        elseif c == "}" then depth = depth - 1 end
        if depth == 0 then return false end  -- exited the mode table
      end
      return true
    end
  end
  return false
end

--- True iff `line` looks like a keymap registration -- a strong context
--- where short single-/double-character lhs are safe to match. Short
--- lhs (e.g. `<`, `>`, `T`, `v`) match countless unrelated quoted
--- string literals and only become trustworthy in actual reg lines.
--- `in_keys_block` (optional, computed by `compute_keys_blocks`) flags
--- lines that sit inside a multi-line `keys = { ... }` lazy spec; the
--- `keys = {` opener may be several lines above the entry being tested.
local function line_is_strong_context(line, in_keys_block)
  if in_keys_block then return true end
  return line:find("vim%.keymap%.set") ~= nil
      or line:find("vim%.api%.nvim_set_keymap") ~= nil
      or line:find("vim%.api%.nvim_buf_set_keymap") ~= nil
      or line:find("keys%s*=%s*{") ~= nil
      or line:match("^%s*[vnxsoic]?n?o?r?e?map[!]?%s") ~= nil
      or line:find("%f[%w]toggle%s*%(") ~= nil
      or line:find("%f[%w]map%s*%(") ~= nil
end

--- Strip inline Lua comments (`-- ...`) from a line so brace-depth
--- tracking and `keys = {` detection do not trip over commented-out
--- snippets like `-- keys = { ... }` in docstrings.
local function strip_lua_comment(line)
  -- Conservative: cut from the first `--` that is not preceded by
  -- another non-space char that suggests it is inside a string.
  -- For our purposes, even the naive case-insensitive split suffices --
  -- we do not need lexer-grade accuracy, just to skip docstrings.
  local cut = line:find("%-%-")
  if cut then return line:sub(1, cut - 1) end
  return line
end

--- Pre-compute, for each line, whether it sits inside a multi-line
--- `keys = { ... }` block. Brace-depth tracking, single pass.
--- Comments are stripped before detection so `-- keys = { ... }` in a
--- docstring does not (a) start a phantom keys block or (b) contribute
--- to the brace depth. Returns an array `t` where `t[i]` is true iff
--- line `i` is inside a real keys block.
local function compute_keys_blocks(lines)
  local in_keys = {}
  local depth = 0
  local keys_depth = nil
  for i, line in ipairs(lines) do
    local code = strip_lua_comment(line)
    if code:find("keys%s*=%s*{") then
      keys_depth = keys_depth or depth
    end
    in_keys[i] = keys_depth ~= nil
    for c in code:gmatch("[{}]") do
      depth = depth + (c == "{" and 1 or -1)
    end
    if keys_depth and depth <= keys_depth then
      keys_depth = nil
    end
  end
  return in_keys
end

--- Try every quoted-form match position in a canon-text line; return
--- true on the first match that is not rejected by structural filters.
--- For short lhs (≤2 chars) the line must additionally pass the strong
--- keymap-context check, since short forms occur incidentally in many
--- unrelated string literals.
local function line_has_quoted_match(raw_line, canon_line, canon_forms, opts)
  opts = opts or {}
  local short = opts.short
  if short and not line_is_strong_context(raw_line, opts.in_keys_block) then
    return false
  end
  for _, cf in ipairs(canon_forms) do
    if cf ~= "" then
      for _, q in ipairs({ '"', "'" }) do
        local needle = q .. cf .. q
        local search = 1
        while true do
          local mstart, mend = canon_line:find(needle, search, true)
          if not mstart then break end
          if not should_reject_match(raw_line, mstart, mend) then
            return true
          end
          search = mend + 1
        end
      end
    end
  end
  return false
end

--- Locate the defining line of `lhs` within `lines` via a canon-aware
--- text scan.
---
--- `registry.source_forms_split(lhs)` produces every plausible written
--- form (literal, notation, leader-stripped, SearchLeader tail, synonym
--- expansion, etc.); `registry.canon` upper-cases the content inside
--- `<...>` groups so `<c-a>` and `<C-A>` match interchangeably. Pass 1
--- prefers quoted forms in any non-comment line (specific), pass 2
--- handles the `toggle("base", ...)` helper pattern, pass 3 accepts
--- bare multi-char matches in strong keymap-defining contexts.
---
--- `mode` is optional: when provided, lines with conflicting mode
--- evidence are skipped so an `n`-mode `<C-V>` does not land on the
--- `i`-mode `<C-v>` definition in the same file.
--- `declared` says the file is known to declare the key, so that a short lhs
--- is also taken from the head of a row (`{ "ds", ...`).
--- Side-effect-free. Returns the 1-based line number, or 0 on no match.
---@param lines string[]
---@param lhs string
---@param mode? string
---@param declared? boolean
---@return integer
function M.find_lhs_line(lines, lhs, mode, declared)
  local registry = forms
  local primary_forms, tail_forms = registry.source_forms_split(lhs)
  local primary_canon, tail_canon = {}, {}
  for _, f in ipairs(primary_forms) do primary_canon[#primary_canon + 1] = registry.canon(f) end
  for _, f in ipairs(tail_forms)    do tail_canon[#tail_canon + 1] = registry.canon(f) end
  -- Combined view used by the bare-context (pass 3) loop.
  local forms, canon_forms = {}, {}
  for _, f in ipairs(primary_forms) do forms[#forms + 1] = f; canon_forms[#canon_forms + 1] = registry.canon(f) end
  for _, f in ipairs(tail_forms)    do forms[#forms + 1] = f; canon_forms[#canon_forms + 1] = registry.canon(f) end

  -- Lua single-line comment; vimscript `"` comment is intentionally NOT
  -- treated as a comment here because Lua lines frequently start with a
  -- quoted string (lazy spec `"<lhs>", ...`) that would be misclassified.
  local function is_comment(line)
    return line:match("^%s*%-%-") ~= nil
  end

  -- Pass 1: quoted form in any non-comment, mode-compatible line.
  -- Primary forms match anywhere except in mode-arg / hash-key
  -- positions; SL-tail forms (`"/"`, `"<Space>"`) additionally require
  -- a SearchLeader concatenation context on the line. Short lhs
  -- (≤2 chars) require strong keymap-defining context everywhere
  -- (a multi-line `keys = { ... }` block counts as strong).
  local short_lhs = #lhs <= 2
  local in_keys = compute_keys_blocks(lines)
  for i, line in ipairs(lines) do
    if not is_comment(line) and line_mode_ok(line, mode, lhs) then
      local cline = registry.canon(line)
      local opts = { short = short_lhs,
        in_keys_block = in_keys[i] or (declared and line:find("{%s*[\"']") ~= nil) }
      if line_has_quoted_match(line, cline, primary_canon, opts) then
        return i
      end
      if #tail_canon > 0 and registry.line_has_sl_context(line)
         and line_has_quoted_match(line, cline, tail_canon, opts) then
        return i
      end
    end
  end

  -- Pass 2: toggle("base", ...) for bracket-prefixed lhs.
  local tbase = lhs:match("^[%[%]](.*)$")
  if tbase and tbase ~= "" then
    local ctbase = registry.canon(tbase)
    for i, line in ipairs(lines) do
      if not is_comment(line) and line:find("toggle%s*%(") then
        local cline = registry.canon(line)
        if cline:find('"' .. ctbase .. '"', 1, true)
           or cline:find("'" .. ctbase .. "'", 1, true) then
          return i
        end
      end
    end
  end

  -- Pass 2.5: 2-char bracket-prefixed bare match restricted to
  -- vimscript :map-family lines, e.g. toggles/options.lua's `nmap [e
  -- <Plug>(nv-move-up)` heredoc inside `vim.cmd[[...]]`. These lhs
  -- (`[e`, `]e`, etc.) are too short for the multi-char bare pass but
  -- the vimscript-prefix context is specific enough to be safe.
  if #lhs == 2 and (lhs:sub(1,1) == "[" or lhs:sub(1,1) == "]") then
    local cl = registry.canon(lhs)
    for i, line in ipairs(lines) do
      if not is_comment(line) and line_mode_ok(line, mode, lhs)
         and line:match("^%s*[vnxsoic]?n?o?r?e?map[!]?%s") then
        if registry.canon(line):find(cl, 1, true) then return i end
      end
    end
  end

  -- Pass 3: bare multi-char match in strong keymap-defining context.
  -- Includes vimscript `:nmap`/`:map`-style lines so we can pinpoint
  -- toggles/options.lua's `nmap [<Space> <Plug>(nv-blank-up)` registrations
  -- where the lhs is unquoted. Mode-checked so an `i`-only `nnoremap`
  -- block does not catch an `n`-mode lookup.
  for i, line in ipairs(lines) do
    if not is_comment(line) and line_mode_ok(line, mode, lhs) then
      local strong = line:find("vim%.keymap%.set")
                  or line:find("vim%.api%.nvim_set_keymap")
                  or line:find("keys%s*=%s*{")
                  or line:match("^%s*[vnxsoic]?n?o?r?e?map[!]?%s")
                  or line:find("%f[%w]toggle%s*%(")
                  or line:find("%f[%w]map%s*%(")
      if strong then
        local cline = registry.canon(line)
        for idx, cf in ipairs(canon_forms) do
          if #forms[idx] > 2 and cline:find(cf, 1, true) then
            return i
          end
        end
      end
    end
  end

  return 0
end

-- ── Reading files ────────────────────────────────────────────────

--- Source files do not change under a session, so one read per file pays
--- for every question about it; your own files are read again when they do.
---@type table<string, { mtime: integer, lines: string[] }>
local cached_lines = {}

--- Read a file's lines. Returns nil when the file cannot be read.
---@param path string
---@return string[]?
function M.file_lines(path)
  local stat = vim.uv.fs_stat(path)
  if not stat then return nil end
  local c = cached_lines[path]
  if not c or c.mtime ~= stat.mtime.sec then
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then return nil end
    c = { mtime = stat.mtime.sec, lines = lines }
    cached_lines[path] = c
  end
  return c.lines
end

--- The line under your config's lua/ that defines `lhs`: a mapping made in a
--- file another one requires carries no script id to find it by.
---@param lhs string
---@param mode? string
---@return { file: string, line: integer }?
local function in_your_files(lhs, mode)
  local dir = vim.fn.stdpath("config") .. "/lua"
  for name, kind in vim.fs.dir(dir, { depth = 10, follow = true }) do
    if kind ~= "directory" and name:match("%.lua$") then
      local file = dir .. "/" .. name
      local line = M.find_lhs_line(M.file_lines(file) or {}, lhs, mode)
      if line > 0 then return { file = file, line = line } end
    end
  end
end

-- ── Locate and jump ──────────────────────────────────────────────

---@class noethervim.KeymapJumpOpts
---@field buf? integer    The buffer the key was seen in: its own mapping of
---                       the key, when it has one, is the one to find.
---@field source? string  The spec file whose lazy `keys` declare the key,
---                       when the caller has it from `keymap_sources()`.
---@field origin? string  Ownership label from the diff picker. `"plugin"`
---                       keeps a plugin's key from being looked for in your
---                       files, where a match would be a coincidence.

---@class noethervim.KeymapSite
---@field file? string
---@field line? integer
---@field plugin? string  the plugin whose own mapping this is; `file` is
---                       then the spec that installs it
---@field builtin? boolean Neovim's own default mapping

--- The mapping `lhs` runs: `buf`'s own, else the global one.
---@param mode string
---@param lhs string
---@param buf? integer
---@return table? km, boolean? buflocal
local function mapping(mode, lhs, buf)
  if buf and vim.api.nvim_buf_is_valid(buf) then
    for _, km in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      if km.lhs == lhs then return km, true end
    end
  end
  for _, km in ipairs(vim.api.nvim_get_keymap(mode)) do
    if km.lhs == lhs then return km, false end
  end
end

--- Where a keymap is defined, or for a plugin's own mapping the spec that
--- installs the plugin. Opens nothing.
---@param mode string   Keymap mode ("n", "i", "v", etc.)
---@param lhs  string   lhs as nvim_get_keymap reports it
---@param opts? noethervim.KeymapJumpOpts
---@return noethervim.KeymapSite?
function M.locate(mode, lhs, opts)
  opts = opts or {}
  local km, buflocal = mapping(mode, lhs, opts.buf)
  local distro = km ~= nil and require("noethervim.default").class(km.sid) == "distro"

  local files = {} ---@type string[] NoetherVim's or yours, line not known yet
  if buflocal then
    for _, md in ipairs(distro and modes_of(mode) or {}) do
      local source = require("noethervim.keymaps.rows").buffer_source(opts.buf --[[@as integer]], md, lhs)
      local site = source and M.site(source, nil, lhs, md)
      if site then return site end
    end
  else
    local entry = M.lookup(mode, lhs)
    if entry and entry.line then return entry end
    files[#files + 1] = entry and entry.file
    local source = opts.source
    if not source then
      local sources = M.keymap_sources()
      for _, md in ipairs({ mode, unpack(modes_of(mode)) }) do source = source or sources[md .. "|" .. lhs] end
    end
    files[#files + 1] = source
  end

  -- A lazy loading stub points at lazy.nvim, not at whoever declared the key.
  local callback = km and not M.is_lazy_stub(km) and M.callback_file(km.callback) or nil
  if callback and M.origin_of_file(callback) then files[#files + 1] = callback end
  for _, file in ipairs(files) do
    local line = M.find_lhs_line(M.file_lines(file) or {}, lhs, mode)
    if line > 0 then return { file = file, line = line } end
  end
  if km and M.is_nvim_default(km) then return { builtin = true } end

  -- A plugin's own source is not yours to edit and is overwritten on update;
  -- its spec is where one of its keys is changed or switched off.
  if not files[1] and km then
    local script = (km.sid or 0) > 0 and vim.fn.getscriptinfo({ sid = km.sid })[1]
    local plugin = M.plugin_of_file(callback) or M.plugin_of_file(script and script.name or nil)
      or M.plugin_from_rhs(km.rhs)
    if plugin then
      return vim.tbl_extend("force", { plugin = plugin }, in_spec(plugin, lhs, mode) or {})
    end
  end
  if km and not distro and opts.origin ~= "plugin" then
    local site = in_your_files(lhs, mode)
    if site then return site end
  end
  if km and callback and vim.uv.fs_stat(callback) then
    return { file = callback, line = debug.getinfo(km.callback, "S").linedefined }
  end
  return files[1] and { file = files[1] } or nil
end

--- Jump to the source definition of a keymap: opens the file with the cursor
--- on the defining line.
---@param mode string   Keymap mode ("n", "i", "v", etc.)
---@param lhs  string   lhs as nvim_get_keymap reports it
---@param opts? noethervim.KeymapJumpOpts
function M.jump(mode, lhs, opts)
  local function say(msg, ...)
    vim.notify(("NoetherVim: [%s] %s " .. msg):format(mode, lhs, ...), vim.log.levels.INFO)
  end
  local site = M.locate(mode, lhs, opts)
  if not site then return say("has no source file that could be found.") end
  if site.builtin then return say("is Neovim's own mapping (:help default-mappings).") end
  if not site.file then return say("comes from %s, which no spec file claims.", site.plugin) end

  -- Your files open to be edited, and NoetherVim's in dev mode; an installed
  -- copy is replaced on update, so it opens to be read.
  local editable = vim.g.noethervim_dev or M.origin_of_file(site.file) == "user"
  vim.cmd((editable and "edit " or "view ") .. vim.fn.fnameescape(site.file))
  if not editable then vim.bo.readonly = true; vim.bo.modifiable = false end
  if site.line then
    pcall(vim.api.nvim_win_set_cursor, 0, { site.line, 0 })
    vim.cmd("norm! zzzv")
  end
  if site.plugin then
    say("comes from %s; opened the spec that installs it.", site.plugin)
  elseif not site.line then
    say("is set in %s, on a line that could not be found.", vim.fn.fnamemodify(site.file, ":~:."))
  end
end

--- Map each lazy plugin name to every spec file that declares it, in scan
--- order (distro `plugins/`, then `lua/plugins/`, then bundles).
---
--- A plugin is matched by finding its lazy name as a quoted string in a
--- spec file, which handles both the common `"user/repo"` form and dev
--- specs like `"KeyboardMode.nvim"` that carry no slash. Mentions inside
--- a `dependencies = { ... }` block are skipped: the file that lists a
--- plugin as someone else's dependency is not the file that configures it.
---
--- Memoized. The scan reads every spec file, and spec files do not change
--- within a session.
---
---@return table<string, string[]> by_plugin  plugin name -> spec file paths
function M.plugin_spec_files()
  if M._plugin_spec_files then return M._plugin_spec_files end

  local by_plugin = {}
  local init = vim.api.nvim_get_runtime_file("lua/noethervim/init.lua", false)[1]
  local root = init and vim.fn.fnamemodify(init, ":h:h:h")
  if not root then return by_plugin end

  -- Collect files: lua/plugins/ (flat), core/ and bundles/ (category subdirs).
  local files = {}
  local user = vim.fn.stdpath("config") .. "/lua/plugins"
  for name, ftype in vim.fs.dir(user) do
    if (ftype == "file" or ftype == "link") and name:match("%.lua$") then
      files[#files + 1] = vim.fs.joinpath(user, name)
    end
  end
  for _, dir in ipairs({ "core", "bundles" }) do
    for _, entry in ipairs(require("noethervim.util").scan_bundles(root .. "/lua/noethervim/" .. dir)) do
      files[#files + 1] = entry.path
    end
  end

  local plugin_names = {}
  local ok_cfg, lazy_cfg = pcall(require, "lazy.core.config")
  if ok_cfg and lazy_cfg.plugins then
    for name, _ in pairs(lazy_cfg.plugins) do plugin_names[name] = true end
  end

  for _, filepath in ipairs(files) do
    local deps_depth = nil
    local depth = 0
    local seen_in_file = {}
    for _, line in ipairs(vim.fn.readfile(filepath)) do
      if line:find("dependencies") and line:find("{") then
        deps_depth = depth
      end
      for c in line:gmatch("[{}]") do
        depth = depth + (c == "{" and 1 or -1)
      end
      if deps_depth and depth <= deps_depth then
        deps_depth = nil
      end
      if not deps_depth then
        for token in line:gmatch('"([^"]+)"') do
          local tail = token:match("([^/]+)$") or token
          local name = plugin_names[token] and token
                    or plugin_names[tail] and tail
          if name and not seen_in_file[name] then
            seen_in_file[name] = true
            by_plugin[name] = by_plugin[name] or {}
            by_plugin[name][#by_plugin[name] + 1] = filepath
          end
        end
      end
    end
  end

  M._plugin_spec_files = by_plugin
  return by_plugin
end

--- Map resolved keymap lhs values to the spec file that defines them.
--- Combines lazy.nvim's key handler data (key_id -> plugin_name) with a
--- scan of NoetherVim spec files (plugin_name -> file path).
---
--- Both tables are keyed by `<mode>|<resolved_lhs>` (e.g. `"n|<Space>fb"`).
--- Keymaps set directly via vim.keymap.set (not in a lazy spec) are absent
--- from both tables; M.lookup attributes those instead.
---
---@return table<string, string> sources
---     Mapping from `<mode>|<resolved_lhs>` to absolute path of the spec
---     file that registered the key.
---@return table<string, true> managed
---     Set of `<mode>|<resolved_lhs>` for ALL lazy handler keys, including
---     dev/user-only plugins without a mapped spec file. Membership without
---     a corresponding `sources` entry means "lazy registered this but we
---     can't attribute it to a file."
function M.keymap_sources()
  local sources, managed = {}, {}

  -- Build plugin_name -> spec file by scanning for repo strings
  local init = vim.api.nvim_get_runtime_file("lua/noethervim/init.lua", false)[1]
  local root = init and vim.fn.fnamemodify(init, ":h:h:h")
  if not root then return sources, managed end

  local plugin_files_all = M.plugin_spec_files()

  -- File-content cache for attribution-by-lhs.
  local _content = {}
  local function content_of(path)
    if _content[path] == nil then
      local ok, lines = pcall(vim.fn.readfile, path)
      _content[path] = ok and table.concat(lines, "\n") or ""
    end
    return _content[path]
  end

  local registry = forms

  --- Pick the file from `candidates` that actually mentions a source
  --- form of `lhs`; falls back to the first candidate if none match.
  local function pick_file_for_lhs(candidates, lhs)
    if not candidates or #candidates == 0 then return nil end
    if #candidates == 1 then return candidates[1] end
    local forms = registry.source_forms(lhs)
    for _, file in ipairs(candidates) do
      local c = registry.canon(content_of(file))
      for _, f in ipairs(forms) do
        local cf = registry.canon(f)
        if cf ~= ""
           and (c:find('"' .. cf .. '"', 1, true)
                or c:find("'" .. cf .. "'", 1, true)) then
          return file
        end
      end
    end
    return candidates[1]
  end

  -- Iterate over each plugin's own key handlers to get the defining
  -- plugin (not the handler plugin, which managed would give us).
  local ok_cfg, lazy_cfg = pcall(require, "lazy.core.config")
  if ok_cfg and lazy_cfg.plugins then
    for name, plugin in pairs(lazy_cfg.plugins) do
      local candidates = plugin_files_all[name]
      local keys = plugin._ and plugin._.handlers and plugin._.handlers.keys
      if keys then
        for id in pairs(keys) do
          -- Handler ids are resolved terminal codes.
          local base, mode_suffix = id:match("^(.+) %(([^,)]+)%)$")
          if not base or not mode_suffix or #mode_suffix > 2 then
            base = id
            mode_suffix = "n"
          end
          local lhs = forms.resolve_lhs(vim.fn.keytrans(base))
          local key = mode_suffix .. "|" .. lhs
          managed[key] = true
          local file = pick_file_for_lhs(candidates, lhs)
          if file then sources[key] = file end
        end
      end
    end
  end

  return sources, managed
end

return M
