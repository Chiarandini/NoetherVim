--- The live harness's driver (docs/design/snippets.md §21.4, L3): a real
--- terminal Neovim with full NoetherVim from this checkout, snipdex, and the
--- fixture plugins, in a private tmux server. Keys go in through RPC as if
--- typed (nvim_input); state comes back through RPC; what only a terminal
--- shows comes from the captured screen.
---
--- Runs under `nvim -l` (tests/snippets_live.sh). Every directory it uses
--- is its own: config, state and cache are fresh per run, plugins are
--- installed once into a shared data directory (wiped with --fresh).

local D = {}

local env = vim.env
D.repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
D.snipdex = vim.fs.normalize(env.SNIPDEX_DIR or "~/git/snipdex.nvim")
D.tex = vim.fs.normalize(env.NOETHERVIM_TEX_DIR or "~/git/NoetherVim-tex")
-- The NoetherVim the Neovims run: this checkout, or another (a worktree of
-- an older commit, to record what it did) with NOETHERVIM_DIR.
D.nv = vim.fs.normalize(env.NOETHERVIM_DIR or D.repo)
D.nvim = env.LIVE_NVIM or "nvim"
D.tmux = { "tmux", "-L", env.LIVE_TMUX or "snipdex-live" }
D.root = env.LIVE_ROOT -- per run, made by the shell script
D.data = env.LIVE_DATA -- shared plugin installs
D.app = "nvsnip"

local function sh(cmd, opts)
  local r = vim.system(cmd, vim.tbl_extend("force", { text = true }, opts or {})):wait()
  return r.stdout or "", r.code, r.stderr
end
D.sh = sh

-- git, for the fixture repositories: none of your git config (no hooks,
-- no signing), and an author that is nobody's.
local GIT_ENV = {
  GIT_CONFIG_GLOBAL = "/dev/null", GIT_CONFIG_NOSYSTEM = "1",
  GIT_AUTHOR_NAME = "snipdex live", GIT_AUTHOR_EMAIL = "live@example.invalid",
  GIT_COMMITTER_NAME = "snipdex live", GIT_COMMITTER_EMAIL = "live@example.invalid",
}
local function git(dir, ...)
  local env = vim.fn.environ()
  for k, v in pairs(GIT_ENV) do env[k] = v end
  local out, code, err = sh(vim.list_extend({ "git", "-C", dir }, { ... }), { env = env })
  if code ~= 0 then error(("git %s: %s"):format(table.concat({ ... }, " "), err)) end
  return vim.trim(out)
end

D.git = git


local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  if type(lines) == "table" then lines = table.concat(lines, "\n") end
  -- Split here: writefile() would write a newline inside an item as NUL.
  vim.fn.writefile(vim.split(lines, "\n", { plain = true }), path)
end
D.write = write

--- The environment every Neovim of the run shares. Pass it with
--- `clear_env = true`: vim.system adds `env` to the driver's own
--- environment otherwise, and a key set to nil here would be inherited.
function D.environ(extra)
  local e = vim.fn.environ()
  e.NVIM_APPNAME = D.app
  e.XDG_CONFIG_HOME = D.root .. "/config"
  e.XDG_STATE_HOME = D.root .. "/state"
  e.XDG_CACHE_HOME = D.root .. "/cache"
  e.XDG_DATA_HOME = D.data
  -- The driver's own Neovim set these for its children: a Neovim of
  -- another version (--nvim) would load this one's runtime.
  -- NVIM_LOG_FILE too: Neovim exports its own log's path, and the
  -- Neovims started here would write into your ~/.local/state/nvim/nvim.log.
  e.NVIM, e.VIMRUNTIME, e.VIM, e.NVIM_LOG_FILE = nil, nil, nil, nil
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

D.config = function() return D.root .. "/config/" .. D.app end

-- LIVE_CONFIG: run every story on a copy of a real config (yours) rather
-- than a fresh one from init.lua.example. Its init.lua, bundles, plugins,
-- options and keys are kept; the snippet root is the fixtures' all the
-- same, so the stories can say what must expand.
D.copy_of = env.LIVE_CONFIG and vim.fs.normalize(env.LIVE_CONFIG) or nil

--- The user config.lua a story asks for: in a fresh config, as given; on
--- a copy, yours with the story's fields over it.
---@param lua string a chunk returning a table
function D.set_user_config(lua)
  local path = D.config() .. "/lua/user/config.lua"
  if not D.copy_of then return write(path, lua) end
  local yours = D.config() .. "/lua/user/config_yours.lua"
  if not vim.uv.fs_stat(yours) then vim.uv.fs_rename(path, yours) end
  write(path, {
    "-- Written by tests/live/driver.lua: your config.lua, with the story's fields over it.",
    ("local yours = dofile(%q)"):format(yours),
    "local story = (function()", lua, "end)()",
    'return vim.tbl_deep_extend("force", yours, story)',
  })
end

--- Write the config: init.lua from init.lua.example (or yours, with
--- LIVE_CONFIG) loading this checkout with the bundles named, the plugin
--- specs the stories use, your snippet root (a copy of snipdex's fixture
--- root), and a probe module.
---@param opts? { bundles?: string[], user_config?: string, snippets_dir?: string|false, extra_specs?: string[], without?: string[], user_files?: table<string, string[]|false>, specs_outside_user?: boolean, policy?: string[], tex?: boolean }
function D.make_config(opts)
  opts = opts or {}
  if opts.tex then
    opts.bundles = vim.list_extend({ "languages.latex" }, opts.bundles or {})
    opts.extra_specs = vim.list_extend({ ('{ "Chiarandini/NoetherVim-tex", dir = %q }'):format(D.tex) },
      opts.extra_specs or {})
  end
  local cfg = D.config()
  local template
  if D.copy_of then
    vim.fn.mkdir(cfg, "p")
    sh({ "rsync", "-a", "--exclude", "/LuaSnip", "--exclude", ".git", "--exclude", "/snippet-policy.json",
      D.copy_of .. "/", cfg .. "/" })
    template = vim.fn.readfile(cfg .. "/init.lua")
    -- Neovim's experimental ui2, if the config enables it, is left off
    -- (LIVE_KEEP_UI2=1 keeps it): its :write race (neovim/neovim#41417)
    -- sometimes writes a buffer under a garbled name, so a story's save
    -- would pass or fail by chance.
    if env.LIVE_KEEP_UI2 ~= "1" then
      for _, f in ipairs(vim.fs.find(function(name) return name:match("%.lua$") end,
        { path = cfg, type = "file", limit = math.huge })) do
        local lines = vim.fn.readfile(f)
        local changed = false
        for i, l in ipairs(lines) do
          if l:find("vim._core.ui2", 1, true) and l:find("enable", 1, true) and not l:match("^%s*%-%-") then
            lines[i] = "-- (live harness: ui2 left off) " .. l
            changed = true
          end
        end
        if changed then vim.fn.writefile(lines, f) end
      end
      template = vim.fn.readfile(cfg .. "/init.lua")
    end
  else
    template = vim.fn.readfile(D.nv .. "/init.lua.example")
  end
  local init = { template[1], ("vim.g.noethervim_dev = %q"):format(D.nv),
    "-- The live harness's probe, before anything loads.",
    'package.path = vim.fn.stdpath("config") .. "/lua/?.lua;" .. package.path',
    'require("live_probe").install()' }
  for i = 2, #template do init[#init + 1] = template[i] end
  local text = table.concat(init, "\n")
  for _, b in ipairs(opts.bundles or {}) do
    local line = ('{ import = "noethervim.bundles.%s" }'):format(b)
    text = text:gsub("%-%- " .. vim.pesc(line), line)
  end
  -- No update checks, no install prompts: the run is offline after setup.
  text = text:gsub("checker  = { enabled = true }", "checker  = { enabled = false }")
  -- `specs_outside_user`: the fixture plugins come from init.lua's own
  -- spec rather than lua/user/plugins, so they load under
  -- NOETHERVIM_NO_USER too.
  if opts.specs_outside_user then
    local anchor = 'or { "Chiarandini/NoetherVim", import = "noethervim.core" },'
    assert(text:find(anchor, 1, true), "init.lua.example changed: no NoetherVim core spec line")
    text = text:gsub(vim.pesc(anchor), anchor .. '\n\t\t{ import = "live_plugins" },')
  end
  write(cfg .. "/init.lua", text)
  local fx = D.snipdex .. "/tests/fixtures"
  D.write_plugins(opts)
  if opts.user_config or not D.copy_of then D.set_user_config(opts.user_config or "return {}") end
  -- Your snippets: a writable copy of the fixture root, with `user_files`
  -- written over it (false deletes one). `snippets_dir = false`: none.
  vim.fn.mkdir(cfg, "p")
  if opts.snippets_dir ~= false then
    sh({ "cp", "-R", opts.snippets_dir or (fx .. "/user/LuaSnip"), cfg .. "/LuaSnip" })
  end
  for rel, lines in pairs(opts.user_files or {}) do
    if lines then write(cfg .. "/LuaSnip/" .. rel, lines) else os.remove(cfg .. "/LuaSnip/" .. rel) end
  end
  if opts.policy then D.write_policy(opts.policy) end
  -- `tex`: the latex bundle, with your NoetherVim-tex checkout.
  -- The probe, loaded by every Neovim of the run.
  write(cfg .. "/lua/live_probe.lua", vim.fn.readfile(D.repo .. "/tests/live/probe.lua"))
end

--- friendly-snippets as a repository lazy can clone and update like
--- GitHub's: in the shared data directory, one commit on `main` holding
--- snipdex's pinned checkout. (That checkout is a shallow, detached fetch
--- with no branch, and lazy cannot write its lockfile for a clone without
--- one.)
function D.friendly_mirror()
  local src = D.data .. "/friendly-snippets-src"
  if not vim.uv.fs_stat(src .. "/.git/refs/heads/main") then
    vim.fn.delete(src, "rf")
    vim.fn.mkdir(src, "p")
    sh({ "rsync", "-a", "--exclude", ".git", D.snipdex .. "/tests/.deps/friendly-snippets/", src .. "/" })
    D.git(src, "init", "-q", "-b", "main")
    D.git(src, "add", "-A")
    D.git(src, "commit", "-q", "-m", "friendly-snippets as snipdex's tests pin it")
  end
  return src
end

--- The fixture plugins' specs (lua/user/plugins/live.lua): every fixture
--- but those in `without`, then `extra_specs`. Called again by a story to
--- "install" or "remove" a plugin between restarts.
---@param opts { without?: string[], extra_specs?: string[], specs_outside_user?: boolean }
function D.write_plugins(opts)
  local fx = D.snipdex .. "/tests/fixtures"
  local skip = {}
  for _, name in ipairs(opts.without or {}) do skip[name] = true end
  local all = {
    { "snipdex", ('{ "Chiarandini/snipdex.nvim", dir = %q, lazy = true }'):format(D.snipdex) },
    -- Installed as you would (cloned into lazy's root, so its files are
    -- an installed plugin's), from the pinned checkout snipdex's tests use.
    { "friendly-snippets", ('{ "rafamadriz/friendly-snippets", url = %q }'):format(D.friendly_mirror()) },
    { "fx-vscode", ('{ "fx-vscode", dir = %q, name = "fx-vscode" }'):format(fx .. "/fx-vscode") },
    { "fx-lua", ('{ "fx-lua", dir = %q, name = "fx-lua" }'):format(fx .. "/fx-lua") },
    { "fx-manifest", ('{ "fx-manifest", dir = %q, name = "fx-manifest" }'):format(fx .. "/fx-manifest") },
    { "fx-runtime", ('{ "fx-runtime", dir = %q, name = "fx-runtime", ft = "tex", config = function() require("fx_runtime").setup() end }'):format(fx .. "/fx-runtime") },
  }
  local specs = { "-- Written by tests/live/driver.lua.", "return {" }
  for _, p in ipairs(all) do
    if not skip[p[1]] then specs[#specs + 1] = "  " .. p[2] .. "," end
  end
  for _, extra in ipairs(opts.extra_specs or {}) do specs[#specs + 1] = "  " .. extra .. "," end
  specs[#specs + 1] = "}"
  if opts.specs_outside_user then
    write(D.config() .. "/lua/live_plugins.lua", specs)
  else
    write(D.config() .. "/lua/user/plugins/live.lua", specs)
  end
end

D.policy_path = function() return D.config() .. "/snippet-policy.json" end

--- Write snippet-policy.json from records (each a JSON object, one per
--- line, as the canonical writer lays them out).
---@param records string[]
function D.write_policy(records)
  local lines = { "{", '  "version": 1,', '  "migrated": [],', '  "records": [' }
  for i, r in ipairs(records) do lines[#lines + 1] = r .. (i < #records and "," or "") end
  vim.list_extend(lines, { "  ]", "}" })
  write(D.policy_path(), lines)
end

--- A file's bytes, or nil.
function D.read(path)
  local fd = io.open(path, "rb")
  if not fd then return nil end
  local t = fd:read("*a")
  fd:close()
  return t
end

--- fx-updatable as an installed git plugin (§21.2, L4): snipdex's trees
--- v1-v4 as one commit each in a work repository in this story's root,
--- and a bare repository whose main is at `v`. Returns the bare
--- repository's path; call again to move main (`:Lazy update` then
--- fetches it).
---@param v integer
---@return string
function D.updatable(v)
  local work, bare = D.root .. "/fx-updatable-work", D.root .. "/fx-updatable.git"
  if not vim.uv.fs_stat(work) then
    vim.fn.mkdir(work, "p")
    git(work, "init", "-q", "-b", "main")
    for i = 1, 4 do
      vim.fn.delete(work .. "/luasnippets", "rf")
      sh({ "cp", "-R", ("%s/tests/fixtures/fx-updatable/v%d/luasnippets"):format(D.snipdex, i), work .. "/luasnippets" })
      git(work, "add", "-A")
      git(work, "commit", "-q", "-m", "v" .. i)
      git(work, "tag", "v" .. i)
    end
    vim.fn.mkdir(bare, "p")
    git(bare, "init", "-q", "--bare")
  end
  git(work, "push", "-q", "-f", bare, ("v%d^{commit}:refs/heads/main"):format(v))
  return bare
end

--- The commit a tag of fx-updatable's work repository names.
function D.updatable_rev(v)
  return git(D.root .. "/fx-updatable-work", "rev-parse", ("v%d^{commit}"):format(v))
end

--- fx-updatable's install, which lives in the shared data directory:
--- removed before and after each story that installs it.
function D.updatable_dir() return D.data .. "/" .. D.app .. "/lazy/fx-updatable" end

--- Its spec, for `extra_specs`.
function D.updatable_spec(bare)
  return ('{ "fx-updatable", url = %q, name = "fx-updatable", branch = "main" }'):format(bare)
end

--- `:Lazy update fx-updatable` as typed, until its checkout is at `v`;
--- then lazy's window is closed.
function D.lazy_update(h, v)
  local want = D.updatable_rev(v)
  local before = D.probe(h, "lazy_update_count")
  D.keys(h, "<Esc>")
  D.keys(h, ":Lazy update fx-updatable<CR>")
  D.wait(h, function()
    local out, code = sh({ "git", "-C", D.updatable_dir(), "rev-parse", "HEAD" })
    return code == 0 and vim.trim(out) == want
  end, "fx-updatable at v" .. v, 60000)
  -- lazy fires LazyUpdate when every task is done (and only then has
  -- snipdex's reload pass been asked for).
  D.wait(h, function() return D.probe(h, "lazy_update_count") > before end, "LazyUpdate", 60000)
  D.settle(h, 300)
  if D.lua(h, "return vim.bo.filetype") == "lazy" then D.keys(h, "q") end
  -- Its window may not have had focus; it goes either way.
  D.probe(h, "lazy_window", true)
  D.settle(h, 300)
end

--- Install the plugins once (headless), for the shared data directory.
function D.install()
  local out, code, err = sh({ D.nvim, "--headless", "--cmd", "let g:noethervim_auto_install = v:false",
    "+Lazy! install", "+qa" }, { env = D.environ(), clear_env = true, timeout = 900000 })
  if code ~= 0 then error("plugin install failed:\n" .. out .. err) end
end

--- Whether a Neovim waits at a prompt (an error's "Press ENTER"), where a
--- request other than input would wait with it forever. nvim_get_mode is
--- answered even then.
---@return boolean
local function blocked(h)
  local ok, mode = pcall(vim.rpcrequest, h.chan, "nvim_get_mode")
  return ok and type(mode) == "table" and mode.blocking == true or false
end

local n = 0
--- Start a terminal Neovim in tmux, listening on a socket. Returns a
--- handle: `{ name, sock, chan }`.
---@param opts? { file?: string, env?: table, args?: string[], cold?: boolean }
function D.start(opts)
  opts = opts or {}
  n = n + 1
  local name = "nv" .. n
  local sock = D.root .. "/" .. name .. ".sock"
  local cmd = { D.nvim, "--listen", sock, "--cmd", "let g:noethervim_auto_install = v:false" }
  for _, a in ipairs(opts.args or {}) do cmd[#cmd + 1] = a end
  if opts.file then cmd[#cmd + 1] = opts.file end
  local e = D.environ(opts.env)
  local envs = {}
  for k, v in pairs(e) do
    if k:match("^XDG_") or k == "NVIM_APPNAME" or k:match("^NOETHERVIM") or k:match("^SNIPDEX") then
      envs[#envs + 1] = k .. "=" .. vim.fn.shellescape(v)
    end
  end
  -- `-u NVIM`: started from the driver, tmux would hand its $NVIM on, and
  -- a Neovim that sees one thinks it is nested (flatten.nvim calls back).
  local line = "env -u NVIM -u VIMRUNTIME -u VIM -u NVIM_LOG_FILE " .. table.concat(envs, " ") .. " " .. table.concat(vim.tbl_map(vim.fn.shellescape, cmd), " ")
  -- No pipes: the first new-session also starts the tmux server, which
  -- would hold them open, and waiting for the command would never end.
  local tenv = vim.fn.environ()
  tenv.NVIM, tenv.VIMRUNTIME, tenv.VIM, tenv.NVIM_LOG_FILE = nil, nil, nil, nil
  vim.system(vim.list_extend(vim.deepcopy(D.tmux), { "new-session", "-d", "-s", name, "-x", "160", "-y", "48", line }),
    { stdout = false, stderr = false, env = tenv, clear_env = true }):wait()
  local h = { name = name, sock = sock }
  D.last = h
  -- Wait for the screen to draw before connecting: an RPC request sent
  -- while the terminal UI is still attaching can stall the server.
  vim.wait(60000, function()
    return D.screen(h):find("%S") ~= nil
  end, 200)
  local ok = vim.wait(60000, function()
    if not vim.uv.fs_stat(sock) then return false end
    local okc, chan = pcall(vim.fn.sockconnect, "pipe", sock, { rpc = true })
    if okc and chan > 0 then h.chan = chan return true end
    return false
  end, 100)
  if not ok then error("Neovim did not start: " .. D.screen(h)) end
  vim.wait(30000, function()
    if blocked(h) then error("Neovim stopped at a prompt while starting:\n" .. D.screen(h), 0) end
    local okr, v = pcall(vim.rpcrequest, h.chan, "nvim_exec_lua", "return vim.v.vim_did_enter == 1", {})
    return okr and v == true
  end, 100)
  D.lua(h, "require('live_probe').install()")
  -- Warm up: one InsertEnter, as a session's first keys would be, and
  -- wait for blink's keys. Blink maps them once it has loaded, and a story
  -- typing `Ab<Tab>` at once would otherwise beat them on a cold start (a
  -- new Neovim version rebuilding its module cache): the Tab would be a
  -- plain Tab, which no person typing at a person's speed meets.
  if not opts.cold then
    D.keys(h, "i")
    if D.lua(h, "return vim.fn.mode()") == "i" then D.blink_ready(h) end
    D.keys(h, "<Esc>")
  end
  return h
end

--- Fail, with the screen, when a Neovim waits at a prompt.
function D.check(h)
  if blocked(h) then
    local screen = D.screen(h)
    vim.rpcrequest(h.chan, "nvim_input", "<CR>")
    error("Neovim is waiting at a prompt:\n" .. screen, 0)
  end
end

--- Run Lua in a Neovim; returns its value.
function D.lua(h, code, args)
  D.check(h)
  return vim.rpcrequest(h.chan, "nvim_exec_lua", code, args or {})
end

--- Type keys as a person would (termcodes as in mappings; `<lt>` for `<`):
--- one at a time, a few milliseconds apart, then let Neovim settle.
---
--- Not in one burst: a burst lands in the typeahead before any of it runs,
--- faster than anyone types, so what a key sets up for the next ones is not
--- there yet. The first `i` loads blink on InsertEnter, and blink maps its
--- keys from there; a <C-Space> already waiting would miss them.
---
--- `burst`: all at once, as a mapping's right-hand side arrives (a
--- `<Cmd>…<CR>` waits for its command in one piece).
---@param opts? { burst?: boolean }
function D.keys(h, keys, opts)
  if opts and opts.burst then
    vim.rpcrequest(h.chan, "nvim_input", keys)
    return D.settle(h)
  end
  local i, n = 1, #keys
  while i <= n do
    local tok = keys:match("^<[%w%-]+>", i)
    if not tok then
      local c = keys:byte(i)
      local len = c >= 0xF0 and 4 or c >= 0xE0 and 3 or c >= 0xC0 and 2 or 1
      tok = keys:sub(i, i + len - 1)
    end
    vim.rpcrequest(h.chan, "nvim_input", tok)
    i = i + #tok
    vim.wait(30)
  end
  D.settle(h)
end

--- Let a Neovim finish what it is doing: its event loop goes idle.
function D.settle(h, ms)
  vim.wait(ms or 150)
  D.check(h)
  pcall(vim.rpcrequest, h.chan, "nvim_exec_lua", "return vim.wait(50) or true", {})
end

--- Wait until `fn(h)` is truthy, or fail with `what`.
function D.wait(h, fn, what, ms)
  local last
  local ok = vim.wait(ms or 8000, function()
    local okc, v = pcall(fn, h)
    last = okc and v or last
    return okc and v
  end, 100)
  if not ok then error(("timed out waiting for %s\n%s"):format(what, D.screen(h))) end
  return last
end

--- The terminal's screen as text.
function D.screen(h)
  return (sh(vim.list_extend(vim.deepcopy(D.tmux), { "capture-pane", "-p", "-t", h.name })))
end

--- Call a probe function in a Neovim (tests/live/probe.lua).
function D.probe(h, fn, ...)
  return D.lua(h, ("return require('live_probe').%s(...)"):format(fn), { ... })
end

--- Wait for a notice of `kind`; returns them all.
function D.notice(h, kind, ms)
  return D.wait(h, function()
    local list = D.probe(h, "kinds", kind)
    return #list > 0 and list
  end, "a " .. kind .. " notice", ms)
end

--- Wait until blink's keys are mapped in the current buffer. The first
--- InsertEnter loads blink, which maps them once loaded; on a cold start (a
--- new Neovim version rebuilding its module cache) that lands after the
--- next key. A person does not open the menu within those milliseconds of
--- entering insert mode.
function D.blink_ready(h)
  D.wait(h, function()
    return D.lua(h, "return vim.fn.maparg('<C-Space>', 'i', false, true).buffer == 1")
  end, "blink's keys in this buffer")
end

--- The snippet labels in the menu after typing `prefix` and <C-Space> in
--- a fresh line (left in insert mode, the prefix typed). Waits for the
--- menu to list something; `{}` when it lists nothing in time.
function D.menu(h, prefix, keep)
  -- `keep`: empty only the current line (a tex document stays one).
  if keep then
    D.lua(h, "vim.api.nvim_set_current_line('')")
  else
    D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  end
  D.keys(h, "<Esc>")
  D.keys(h, "i" .. prefix)
  D.blink_ready(h)
  D.keys(h, "<C-Space>")
  local labels = {}
  vim.wait(3000, function()
    labels = D.probe(h, "menu")
    return #labels > 0
  end, 100)
  return labels
end

--- Type `trigger<Tab>` in a fresh line; returns the line, back in normal
--- mode. <Tab> alone first: blink expands from vim.schedule.
function D.expand(h, trigger)
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "<Esc>")
  D.keys(h, "i" .. trigger)
  -- A menu that opened as you typed goes first: with completion style
  -- "supertab", <Tab> on an open menu accepts its first item when nothing
  -- expands, and this asks only what Tab expands.
  if D.lua(h, "local ok, cmp = pcall(require, 'blink.cmp'); return ok and cmp.is_menu_visible() or false") then
    D.keys(h, "<C-e>")
  end
  D.keys(h, "<Tab>")
  local line = D.probe(h, "line")
  D.keys(h, "<Esc>")
  return line
end

--- `:w` as typed, until the buffer is written (not modified any more).
---
--- With Neovim's experimental ui2 on (your config enables it), a :write
--- sometimes picks up a garbled file name and fails with "E212: Can't open
--- file for writing: illegal byte sequence" (neovim/neovim#41417); typed
--- again, it writes. That is retried once and counted in D.notes rather
--- than failed: it is Neovim's, and every save in a session can meet it.
function D.save(h)
  D.keys(h, "<Esc>")
  D.keys(h, ":w<CR>")
  local written = vim.wait(3000, function() return not D.lua(h, "return vim.bo.modified") end, 100)
  if not written and tostring(D.lua(h, "return vim.v.errmsg")):find("E212", 1, true) then
    D.notes.ui2_write = (D.notes.ui2_write or 0) + 1
    D.keys(h, ":w<CR>")
  end
  D.wait(h, function() return not D.lua(h, "return vim.bo.modified") end, "the buffer to be written")
end

--- Open the snippet picker as you would: <Space>cs from normal mode.
function D.picker(h)
  D.keys(h, "<Esc>")
  D.keys(h, "<Space>cs")
  D.wait(h, function() return D.probe(h, "picker_open") and #(D.probe(h, "picker_lines") or {}) > 0 end,
    "the snippet picker")
end

--- Put the snippet picker's cursor on a row.
function D.row(h, label, collection, ft)
  D.wait(h, function() return D.probe(h, "picker_goto", label, collection, ft) end,
    ("the row %s (%s, %s)"):format(label, tostring(collection), tostring(ft)))
  D.settle(h)
end

--- The collections view, as you would reach it: the picker, then <A-c>.
function D.collections(h)
  D.picker(h)
  D.keys(h, "<A-c>")
  D.wait(h, function()
    local t = D.probe(h, "picker_title") or ""
    return t:find("Collections", 1, true) and #(D.probe(h, "picker_lines") or {}) > 0
  end, "the collections view")
end

--- Put the collections view's cursor on a collection (or an orphaned
--- choice, by its name or file).
function D.coll(h, id, orphan)
  D.wait(h, function() return D.probe(h, "coll_goto", id, orphan) end, "the collection " .. id)
  D.settle(h)
end

--- The rendered line of the collections view for `id`.
function D.coll_line(h, id)
  for _, l in ipairs(D.probe(h, "picker_lines") or {}) do
    if l:find(" " .. id .. " ", 1, true) then return l end
  end
end

--- In the vim.ui.select that is open (or opens), choose `text`: put the
--- cursor on it and press <CR>.
function D.choose(h, text)
  D.wait(h, function() return D.probe(h, "select_goto", text) end, "the choice " .. text)
  D.settle(h)
  D.keys(h, "<CR>")
  D.settle(h, 300)
end

--- A tex buffer as a document (VimTeX tells prose from maths inside
--- one): `lines` between \begin{document} and \end{document}, the cursor
--- on the first of them.
function D.tex_file(path, lines)
  D.write(path, vim.list_extend({ "\\documentclass{article}", "\\begin{document}" },
    vim.list_extend(vim.deepcopy(lines or { "" }), { "\\end{document}" })))
  return path
end

--- The line after typing `keys` at the end of a line holding `prefix`
--- (set, not typed), back in normal mode. For autosnippets, which expand
--- as the keys arrive.
function D.typed_after(h, prefix, keys)
  D.lua(h, "vim.api.nvim_set_current_line(...)", { prefix })
  D.keys(h, "<Esc>")
  D.keys(h, "A" .. keys)
  D.settle(h, 300)
  local line = D.probe(h, "line")
  D.keys(h, "<Esc>")
  return line
end

--- Close whatever picker is open.
function D.close(h)
  for _ = 1, 4 do
    if not D.probe(h, "picker_open") then return end
    D.keys(h, "<Esc>")
  end
  error("the picker would not close\n" .. D.screen(h))
end

--- Quit and start again in the same root.
function D.restart(h, opts)
  D.stop(h)
  return D.start(opts)
end

--- Quit a Neovim without writing a session, and close its tmux session.
function D.stop(h)
  for _ = 1, 3 do
    if not blocked(h) then break end
    pcall(vim.rpcrequest, h.chan, "nvim_input", "<CR>")
    vim.wait(200)
  end
  pcall(vim.rpcrequest, h.chan, "nvim_exec_lua", [[
    pcall(function() require("persistence").stop() end)
    vim.g.minisessions_disable = true
    vim.schedule(function() vim.cmd("qa!") end)
  ]], {})
  pcall(vim.fn.chanclose, h.chan)
  vim.wait(300)
  sh(vim.list_extend(vim.deepcopy(D.tmux), { "kill-session", "-t", h.name }))
end

function D.kill_server()
  sh(vim.list_extend(vim.deepcopy(D.tmux), { "kill-server" }))
end

-- Assertions -----------------------------------------------------------------

D.pass, D.fail, D.failures = 0, 0, {}
D.notes = {} -- things met and worked around, reported at the end
D.story = "?"
function D.ok(what, cond, detail)
  if cond then
    D.pass = D.pass + 1
  else
    D.fail = D.fail + 1
    local msg = ("FAIL %s: %s%s"):format(D.story, what, detail and (" -- " .. tostring(detail)) or "")
    D.failures[#D.failures + 1] = msg
    io.stdout:write(msg .. "\n")
  end
end
--- End the story here, saying why it did not run.
function D.skip(why)
  D.skipped = why
end

function D.eq(what, got, want)
  D.ok(what, vim.deep_equal(got, want), ("got %s, want %s"):format(vim.inspect(got), vim.inspect(want)))
end

return D
