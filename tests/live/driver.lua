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
D.tmux = { "tmux", "-L", "snipdex-live" }
D.root = env.LIVE_ROOT -- per run, made by the shell script
D.data = env.LIVE_DATA -- shared plugin installs
D.app = "nvsnip"

local function sh(cmd, opts)
  local r = vim.system(cmd, vim.tbl_extend("force", { text = true }, opts or {})):wait()
  return r.stdout or "", r.code, r.stderr
end
D.sh = sh

local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(type(lines) == "string" and vim.split(lines, "\n", { plain = true }) or lines, path)
end
D.write = write

--- The environment every Neovim of the run shares.
function D.environ(extra)
  local e = vim.fn.environ()
  e.NVIM_APPNAME = D.app
  e.XDG_CONFIG_HOME = D.root .. "/config"
  e.XDG_STATE_HOME = D.root .. "/state"
  e.XDG_CACHE_HOME = D.root .. "/cache"
  e.XDG_DATA_HOME = D.data
  e.NVIM = nil
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

D.config = function() return D.root .. "/config/" .. D.app end

--- Write the config: init.lua from init.lua.example loading this checkout
--- with the bundles named, the plugin specs the stories use, your snippet
--- root (a copy of snipdex's fixture root), and a probe module.
---@param opts? { bundles?: string[], user_config?: string, snippets_dir?: string|false, extra_specs?: string[], without?: string[], user_files?: table<string, string[]|false>, specs_outside_user?: boolean, policy?: string[] }
function D.make_config(opts)
  opts = opts or {}
  local cfg = D.config()
  local template = vim.fn.readfile(D.nv .. "/init.lua.example")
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
  write(cfg .. "/lua/user/config.lua", opts.user_config or "return {}")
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
  -- The probe, loaded by every Neovim of the run.
  write(cfg .. "/lua/live_probe.lua", vim.fn.readfile(D.repo .. "/tests/live/probe.lua"))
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
    { "friendly-snippets", ('{ "rafamadriz/friendly-snippets", url = %q }'):format(D.snipdex .. "/tests/.deps/friendly-snippets") },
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

--- Install the plugins once (headless), for the shared data directory.
function D.install()
  local out, code, err = sh({ D.nvim, "--headless", "--cmd", "let g:noethervim_auto_install = v:false",
    "+Lazy! install", "+qa" }, { env = D.environ(), timeout = 900000 })
  if code ~= 0 then error("plugin install failed:\n" .. out .. err) end
end

local n = 0
--- Start a terminal Neovim in tmux, listening on a socket. Returns a
--- handle: `{ name, sock, chan }`.
---@param opts? { file?: string, env?: table, args?: string[] }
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
  local line = "env -u NVIM " .. table.concat(envs, " ") .. " " .. table.concat(vim.tbl_map(vim.fn.shellescape, cmd), " ")
  -- No pipes: the first new-session also starts the tmux server, which
  -- would hold them open, and waiting for the command would never end.
  local tenv = vim.fn.environ()
  tenv.NVIM = nil
  vim.system(vim.list_extend(vim.deepcopy(D.tmux), { "new-session", "-d", "-s", name, "-x", "160", "-y", "48", line }),
    { stdout = false, stderr = false, env = tenv, clear_env = true }):wait()
  local h = { name = name, sock = sock }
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
    local okr, v = pcall(vim.rpcrequest, h.chan, "nvim_exec_lua", "return vim.v.vim_did_enter == 1", {})
    return okr and v
  end, 100)
  D.lua(h, "require('live_probe').install()")
  return h
end

--- Run Lua in a Neovim; returns its value.
function D.lua(h, code, args)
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

--- The snippet labels in the menu after typing `prefix` and <C-Space> in
--- a fresh line (left in insert mode, the prefix typed). Waits for the
--- menu to list something; `{}` when it lists nothing in time.
function D.menu(h, prefix)
  D.lua(h, "vim.api.nvim_buf_set_lines(0, 0, -1, false, { '' })")
  D.keys(h, "<Esc>")
  D.keys(h, "i" .. prefix)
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
  D.keys(h, "<Tab>")
  local line = D.probe(h, "line")
  D.keys(h, "<Esc>")
  return line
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
function D.eq(what, got, want)
  D.ok(what, vim.deep_equal(got, want), ("got %s, want %s"):format(vim.inspect(got), vim.inspect(want)))
end

return D
