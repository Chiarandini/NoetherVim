---@bundle debug
---@desc breakpoints and stepping (needs a language bundle)
---@companion languages
---@about nvim-dap with a multi-panel sidebar and inline virtual text for
---       variable values, plus snacks pickers over commands, breakpoints,
---       variables and frames. The debugger itself is language-agnostic and
---       needs nothing installed; each language bundle registers its own
---       adapter when this bundle is also enabled.
---@requires none
-- NoetherVim bundle: Debug (DAP)
-- Enable with: { import = "noethervim.bundles.tools.debug" }
--
-- Provides:
--   • nvim-dap + nvim-dap-ui (multi-panel sidebar), virtual text
--   • inline snacks pickers: SearchLeader+D* for commands/breakpoints/variables/frames
--   • the Neovim Lua adapter, which needs no external tooling
--
-- Language adapters live with their language, and activate only when both
-- that bundle and this one are enabled (lazy.nvim `optional = true`):
--   • languages/python.lua:  debugpy, via nvim-dap-python
--   • languages/go.lua:      delve, via nvim-dap-go
--   • languages/web-dev.lua: vscode-js-debug, for JavaScript and TypeScript
--   • languages/c-cpp.lua:   codelldb, for C and C++
--   • languages/java.lua:    java-debug-adapter, loaded into jdtls
--   • languages/rust.lua:    codelldb or lldb-dap; rustaceanvim loads the
--                            configurations from rust-analyzer, but only once
--                            one of those adapters resolves. Until then the
--                            list is empty; :checkhealth noethervim says so
--
-- Related bundles (enable separately):
--   • test.lua:        neotest test runner
--   • repl.lua:        iron.nvim REPL
--   • task-runner.lua: overseer + compiler.nvim
local SearchLeader = require("noethervim.util").search_leader

-- ─── DAP snacks pickers ────────────────────────────────────────────────────
-- Five thin pickers that read from dap state and feed Snacks.picker.
-- Behavioural parity with telescope-dap, minus its treesitter-based variable
-- location enrichment (not critical; restore if requested).

local dap_pickers = {}

---List every function exposed by the `dap` module and run the one selected.
dap_pickers.commands = function()
	local dap = require("dap")
	local items = {}
	for k, v in pairs(dap) do
		if type(v) == "function" then
			table.insert(items, { text = k, _name = k })
		end
	end
	require("snacks").picker({
		title   = "DAP Commands",
		items   = items,
		format  = function(item) return { { item._name } } end,
		confirm = function(picker, item)
			picker:close()
			if item then dap[item._name]() end
		end,
	})
end

---List every dap configuration; dap.run() the one selected.
dap_pickers.configurations = function()
	local dap   = require("dap")
	local items = {}
	for _, configs in pairs(dap.configurations or {}) do
		for _, config in ipairs(configs) do
			table.insert(items, {
				text    = config.type .. ": " .. config.name,
				preview = { text = vim.inspect(config), ft = "lua" },
				_config = config,
			})
		end
	end
	if #items == 0 then
		vim.notify("[dap] no configurations loaded", vim.log.levels.INFO)
		return
	end
	require("snacks").picker({
		title   = "DAP Configurations",
		items   = items,
		format  = function(item) return { { item.text } } end,
		preview = "preview",
		confirm = function(picker, item)
			picker:close()
			if not item then return end
			if item._config.request == "custom" then
				vim.cmd(item._config.command)
			else
				dap.run(item._config)
			end
		end,
	})
end

---List all breakpoints; jump to the selected one, or <C-d> to delete it.
dap_pickers.list_breakpoints = function()
	local breakpoints = require("dap.breakpoints")
	local items = {}
	for bufnr, buf_bps in pairs(breakpoints.get()) do
		local path = vim.api.nvim_buf_get_name(bufnr)
		local rel  = vim.fn.fnamemodify(path, ":.")
		for _, bp in ipairs(buf_bps) do
			local ok, lines = pcall(vim.api.nvim_buf_get_lines, bufnr, bp.line - 1, bp.line, false)
			local line = (ok and lines[1]) or ""
			table.insert(items, {
				text   = string.format("%s:%d %s", rel, bp.line, line),
				file   = path,
				pos    = { bp.line, 0 },
				_bufnr = bufnr,
				_lnum  = bp.line,
				_label = string.format("%s:%d", rel, bp.line),
				_line  = vim.trim(line),
				_cond  = bp.condition,
				_log   = bp.logMessage,
			})
		end
	end
	if #items == 0 then
		vim.notify("[dap] no breakpoints", vim.log.levels.INFO)
		return
	end
	require("snacks").picker({
		title   = "DAP Breakpoints",
		items   = items,
		preview = "file",
		format  = function(item)
			local ret = {}
			ret[#ret + 1] = { item._label, "SnacksPickerFile" }
			if item._cond then
				ret[#ret + 1] = { " [cond: ", "Comment" }
				ret[#ret + 1] = { item._cond, "DiagnosticWarn" }
				ret[#ret + 1] = { "]", "Comment" }
			end
			if item._log then
				ret[#ret + 1] = { " [log: ", "Comment" }
				ret[#ret + 1] = { item._log, "DiagnosticHint" }
				ret[#ret + 1] = { "]", "Comment" }
			end
			if item._line ~= "" then
				ret[#ret + 1] = { "  " .. item._line, "Comment" }
			end
			return ret
		end,
		actions = {
			dap_delete_breakpoint = function(picker)
				local item = picker:current()
				if not item then return end
				breakpoints.remove(item._bufnr, item._lnum)
				-- Match dap.toggle_breakpoint: push the buffer's remaining breakpoints
				-- to any live sessions so the adapter stays in sync.
				local remaining = breakpoints.get(item._bufnr)
				for _, s in pairs(require("dap").sessions()) do
					s:set_breakpoints(remaining)
				end
				picker:close()
				vim.schedule(dap_pickers.list_breakpoints)
			end,
		},
		win = {
			input = { keys = { ["<C-d>"] = { "dap_delete_breakpoint", mode = { "i", "n" }, desc = "delete breakpoint" } } },
			list  = { keys = { ["<C-d>"] = { "dap_delete_breakpoint", desc = "delete breakpoint" } } },
		},
	})
end

---List variables in the current frame's scopes.
dap_pickers.variables = function()
	local session = require("dap").session()
	local frame   = session and session.current_frame
	if not frame then
		vim.notify("[dap] no active frame", vim.log.levels.INFO)
		return
	end
	local items = {}
	for _, scope in pairs(frame.scopes or {}) do
		for _, v in pairs(scope.variables or {}) do
			if v.type ~= "" and v.value ~= "" then
				local line = string.format("%s(%s) = %s", v.name, v.type,
					(v.value or ""):gsub("\n", " "))
				table.insert(items, { text = line, _var = v })
			end
		end
	end
	require("snacks").picker({
		title   = "DAP Variables",
		items   = items,
		format  = function(item) return { { item.text } } end,
	})
end

-- ─── Callstack line highlighting ──────────────────────────────────────────
-- Dim every line on the current stack that isn't the active frame, so the
-- call chain is visible in-buffer. Redrawn on stop and on frame switches
-- (after.scopes fires on any frame change); cleared on continue/exit.

local callstack_ns     = vim.api.nvim_create_namespace("noethervim_dap_callstack")
local callstack_frames = {}

local function callstack_clear_all()
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(bufnr) then
			vim.api.nvim_buf_clear_namespace(bufnr, callstack_ns, 0, -1)
		end
	end
end

local function callstack_current_id()
	local s = require("dap").session()
	return s and s.current_frame and s.current_frame.id or nil
end

local function callstack_draw_in_buf(bufnr, path)
	vim.api.nvim_buf_clear_namespace(bufnr, callstack_ns, 0, -1)
	local current_id = callstack_current_id()
	for _, fr in ipairs(callstack_frames) do
		local fr_path = fr.source and fr.source.path
		if fr_path == path and fr.line and fr.id ~= current_id then
			pcall(vim.api.nvim_buf_set_extmark, bufnr, callstack_ns, fr.line - 1, 0, {
				line_hl_group = "DapCallStackFrame",
				priority      = 10,
			})
		end
	end
end

local function callstack_redraw()
	callstack_clear_all()
	local by_path = {}
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(bufnr) then
			local name = vim.api.nvim_buf_get_name(bufnr)
			if name ~= "" then by_path[name] = bufnr end
		end
	end
	local current_id = callstack_current_id()
	for _, fr in ipairs(callstack_frames) do
		local fr_path = fr.source and fr.source.path
		if fr_path and fr.line and fr.id ~= current_id then
			local bufnr = by_path[fr_path]
			if bufnr then
				pcall(vim.api.nvim_buf_set_extmark, bufnr, callstack_ns, fr.line - 1, 0, {
					line_hl_group = "DapCallStackFrame",
					priority      = 10,
				})
			end
		end
	end
end

---List the current call stack; jump to the selected frame.
dap_pickers.frames = function()
	local session = require("dap").session()
	if not session or not session.stopped_thread_id then
		vim.notify("[dap] cannot move frame -- no stopped thread", vim.log.levels.INFO)
		return
	end
	local frames = session.threads[session.stopped_thread_id].frames
	local items  = {}
	for _, fr in ipairs(frames) do
		table.insert(items, {
			text = fr.name,
			file = fr.source and fr.source.path or nil,
			pos  = { fr.line or 1, fr.column or 0 },
			_frame = fr,
		})
	end
	require("snacks").picker({
		title   = "DAP Frames",
		items   = items,
		format  = function(item) return { { item.text } } end,
		confirm = function(picker, item)
			picker:close()
			if item then session:_frame_set(item._frame) end
		end,
	})
end

-- Whether you ended the session, and not the program: then there is nothing
-- to say, and no output to keep the panels for.
local by_you = false

--- End debugging, in one of the ways there are, and close the panels. With no
--- session it closes the panels a finished program left.
---@param how fun(dap: table, session: table?)
local function stop(how)
	local dap = require("dap")
	local session = dap.session()
	by_you = session ~= nil
	if session or not package.loaded.dapui then how(dap, session) end
	if package.loaded.dapui then require("dapui").close({}) end
end

-- JavaScript's debugger runs a program in a session under its own, and closing
-- only that one leaves the browser open and the outer session half alive.
---@param dap table
---@param session table?
---@return boolean
local function ended_whole(dap, session)
	if not (session and session.parent and session.config.request ~= "attach") then return false end
	dap.terminate({ hierarchy = true })
	return true
end

local function quit_session()
	stop(function(dap, session)
		if not ended_whole(dap, session) then dap.close() end
	end)
end

local function terminate()
	stop(function(dap, session)
		if not ended_whole(dap, session) then dap.terminate() end
	end)
end

---Report what is being debugged and where it has stopped. The same facts are
---spread across the panels; this is the one-key answer to "what am I even
---attached to", useful when a config was picked minutes ago or when an
---adapter has spawned child sessions.
local function session_report()
	local ic      = require("noethervim.util.icons")
	local session = require("dap").session()

	local function report(msg)
		vim.notify(msg, vim.log.levels.INFO, { title = "Debugger", icon = ic.debug })
	end

	if not session then
		report("No session")
		return
	end

	local cfg   = session.config or {}
	local lines = { ("%s (%s %s)"):format(cfg.name or "unnamed", cfg.type or "?", cfg.request or "?") }

	local frame = session.current_frame
	if session.stopped_thread_id and frame then
		local where = frame.name or "?"
		local src   = frame.source and (frame.source.path or frame.source.name)
		if src then
			where = ("%s  %s:%d"):format(where, vim.fn.fnamemodify(src, ":t"), frame.line or 0)
		end
		lines[#lines + 1] = "stopped at " .. where
	elseif session.initialized then
		lines[#lines + 1] = "running"
	else
		lines[#lines + 1] = "starting"
	end

	local function plural(n, noun)
		return ("%d %s%s"):format(n, noun, n == 1 and "" or "s")
	end
	local threads = vim.tbl_count(session.threads or {})
	if threads > 0 then lines[#lines + 1] = plural(threads, "thread") end
	local children = vim.tbl_count(session.children or {})
	if children > 0 then lines[#lines + 1] = plural(children, "child session") end

	report(table.concat(lines, "\n"))
end

---The statusline's debugger, clicked: what one can do now, each with its key.
local function menu()
	local dap = require("dap")
	local session = dap.session()
	if not session then return end
	local frame = session.stopped_thread_id and session.current_frame
	local items = frame and {
		{ "Go to that line", "<Leader>dj", dap.focus_frame },
		{ "Continue", "<F5>", dap.continue },
		{ "Next line", "<F10>", dap.step_over },
	} or { { "Pause", "<Leader>dp", dap.pause } }
	vim.list_extend(items, { { "Show or hide panels", "<C-w><C-d>", function() require("dapui").toggle() end },
		{ "Stop", "<S-F5>", terminate } })
	local file = frame and frame.source and (frame.source.path or frame.source.name)
	vim.ui.select(items, {
		prompt = "Debugger: " .. (file and ("stopped at %s, line %d"):format(vim.fs.basename(file), frame.line) or frame and "stopped" or "running"),
		format_item = function(i) return ("%-22s %s"):format(i[1], require("noethervim.util").shown(i[2])) end,
	}, function(item) if item then item[3]() end end)
end

-- ─── The stepping tier ─────────────────────────────────────────────────────
-- Function keys, because these six are pressed dozens of times per session
-- and every other debugger in the world puts them here.
--
-- Bound in insert mode as well as normal. The REPL is a prompt buffer: the
-- moment you type an expression into it you are in insert mode, and a
-- normal-only stepping key is silent there. The console is a terminal, and
-- gets the same six buffer-locally in `config` below; mapping terminal mode
-- globally would take the function keys away from every htop, mc and lazygit
-- running in an ordinary `:terminal`.
--
-- Each also gets a <Leader>d alias, because a function key is the one class
-- of key something else can swallow before Neovim sees it: macOS claims F11
-- for Show Desktop, Apple keyboards need `fn` unless the standard-function-
-- keys setting is on, and <F17>/<F23> (shift+F5, shift+F11) only arrive from
-- a terminal that encodes shifted function keys. The aliases keep the
-- debugger drivable on a machine where any of that goes wrong.
--
-- The alias letters are gdb's, which is the debugger vocabulary a Vim user
-- already has: n(ext), s(tep), f(inish). `dd` doubles the namespace prefix
-- for its primary action; `dS` and `dT` are the two heavy session verbs, and
-- sit beside `dt` (disconnect). The gdb-obvious `dc` and `dr` were already
-- taken by clear-breakpoints and refresh-virtual-text.
--
-- The two shifted keys are bound under both spellings. They are separate
-- keycodes, not synonyms: a terminal speaking the kitty keyboard protocol
-- sends <S-F5>, one on the legacy xterm scheme sends the F17 the shifted key
-- historically stood for, and whichever half is missing is a key that does
-- nothing.
local stepping = {
	{ keys = { "<F5>"  },            action = "continue",  label = "Continue",  alias = "dd" },
	{ keys = { "<F6>"  },            action = "restart",   label = "Restart",   alias = "dS" },
	{ keys = { "<S-F5>",  "<F17>" }, action = "terminate", label = "Terminate", alias = "dT" },
	{ keys = { "<F10>" },            action = "step_over", label = "Step Over", alias = "dn" },
	{ keys = { "<F11>" },            action = "step_into", label = "Step Into", alias = "ds" },
	{ keys = { "<S-F11>", "<F23>" }, action = "step_out",  label = "Step Out",  alias = "df" },
}

local followed = {} ---@type table<integer, true>

---Keep the console at its last lines in a window you are not in. Starting a
---program clears the terminal, and such a window stayed scrolled to where
---the program before had ended: it looked empty, with a question in it.
---@param buf integer
local function follow(buf)
	if followed[buf] or not vim.api.nvim_buf_is_valid(buf) then return end
	local waiting = false
	followed[buf] = vim.api.nvim_buf_attach(buf, false, {
		on_lines = function()
			if waiting then return end
			waiting = true
			vim.defer_fn(function()
				waiting = false
				if not vim.api.nvim_buf_is_valid(buf) then return end
				for _, win in ipairs(vim.fn.win_findbuf(buf)) do
					if win ~= vim.api.nvim_get_current_win() then
						vim.api.nvim_win_call(win, function()
							-- Not the last line: blank ones of the program before stay.
							local last = math.max(1, vim.fn.prevnonblank("$"))
							local top = math.max(1, last - vim.api.nvim_win_get_height(win) + 1)
							vim.fn.winrestview({ topline = top, lnum = last, col = 0 })
						end)
					end
				end
			end, 30)
		end,
		on_detach = function() followed[buf] = nil end,
	}) or nil
end

---Start, after asking what when `again`. Starting saves first, since what is
---debugged is what is on disk, and says what is known to be in the way.
---@param again? boolean
local function start(again)
	local why = require("noethervim.language").ready("debug")
		or require("noethervim.run").save(vim.api.nvim_get_current_buf())
	if why then return vim.notify(require("noethervim.util").shown(why), vim.log.levels.WARN, { title = "Debugger" }) end
	require("noethervim.lib.shared.debug").start(require("dap"), again)
end

---Start, or continue a stopped session.
local function continue()
	local dap = require("dap")
	if next(dap.sessions()) then return dap.continue() end
	start()
end

---Start something else than the last time.
local function choose()
	if next(require("dap").sessions()) then
		return vim.notify(require("noethervim.util").shown("A program is being debugged. Press `<Leader>dT` to stop it."),
			vim.log.levels.WARN, { title = "Debugger" })
	end
	start(true)
end

---@param action string
local function step(action)
	if action == "continue" then return continue() end
	if action == "terminate" then return terminate() end
	require("dap")[action]()
end

---Both tiers as lazy.nvim key specs, from one table so a function key and
---its alias cannot drift apart.
local function stepping_keys()
	local keys = {}
	for _, s in ipairs(stepping) do
		local action = function() step(s.action) end
		for _, lhs in ipairs(s.keys) do
			keys[#keys + 1] = { lhs, action, mode = { "n", "i" }, desc = "DAP: " .. s.label }
		end
		keys[#keys + 1] = { "<leader>" .. s.alias, action, desc = "DAP: " .. s.label }
	end
	return keys
end

---@param mode string|string[]
---@param buffer integer|nil
local function bind_stepping(mode, buffer)
	for _, s in ipairs(stepping) do
		for _, lhs in ipairs(s.keys) do
			vim.keymap.set(mode, lhs, function() step(s.action) end, {
				buf    = buffer,
				desc   = "DAP: " .. s.label,
			})
		end
	end
end

return {

	-- ── DAP client ────────────────────────────────────────────────────────────
	{ -- Debug Adapter Protocol client
		"mfussenegger/nvim-dap",
		-- Debug adapter binaries are collected in `opts.mason_install`, the
		-- same shape conform and nvim-lint use for formatters and linters.
		-- Registering `dap.adapters.codelldb` is only half the job: a
		-- configuration naming an adapter whose binary was never installed
		-- fails at the moment you pick it, which is the worst place to find
		-- out. Language bundles append with `opts = function(_, opts) ... end`.
		--
		-- Deliberately no `opts = { mason_install = {} }` seed here. lazy
		-- replaces arrays rather than merging them, and the stock init.lua
		-- imports languages/ before tools/, so a table on this fragment merges
		-- last and silently erases everything the language bundles appended.
		-- The opts functions create the list themselves; `config` treats a nil
		-- as an empty one.
		opts_extend = { "mason_install" },
		dependencies = {
			{
				"rcarriga/nvim-dap-ui",
				dependencies = { "nvim-neotest/nvim-nio" },
				lazy = true,
				opts = {
					-- Right sidebar holds inspection panels simultaneously.
					-- Bottom tray holds interactive REPL + process console.
					layouts = {
						{
							position = "right",
							size = 50,
							elements = {
								{ id = "scopes",      size = 0.30 },
								{ id = "watches",     size = 0.25 },
								{ id = "stacks",      size = 0.25 },
								{ id = "breakpoints", size = 0.20 },
							},
						},
						{
							position = "bottom",
							size = 10,
							elements = {
								{ id = "repl",    size = 0.5 },
								{ id = "console", size = 0.5 },
							},
						},
					},
					controls = { enabled = true, element = "repl" },
					floating = { border = "rounded" },
				},
				-- The panels' wiring lives here, not in nvim-dap's config: a
				-- `require("dapui")` that comes first (a key of yours, a row)
				-- loads this plugin, whose module requires nvim-dap, and an
				-- nvim-dap config requiring dapui back would find it half loaded.
				config = function(_, opts)
					local dap, dapui = require("dap"), require("dapui")
					dapui.setup(opts)

					-- The console is on screen before the program starts in it: a
					-- terminal made for a window it is not in is scrolled past
					-- the first lines, and looks empty.
					local console = dap.defaults.fallback.terminal_win_cmd
					if type(console) == "function" then
						dap.defaults.fallback.terminal_win_cmd = function(config)
							pcall(dapui.open, {})
							local buf = console(config)
							local win = vim.fn.bufwinid(buf)
							vim.schedule(function() follow(buf) end)
							return buf, win ~= -1 and win or nil
						end
					end

					-- The console panel is the debuggee's terminal, so a cursor in
					-- it is in terminal mode and every global mapping is off. Give
					-- it the stepping tier back, buffer-locally.
					vim.api.nvim_create_autocmd("FileType", {
						group    = vim.api.nvim_create_augroup("noethervim_dap_console_keys", { clear = true }),
						pattern  = "dapui_console",
						callback = function(args)
							bind_stepping("t", args.buf)
							-- With the program gone, the next key typed there would
							-- close the panel, and the layout with it.
							vim.api.nvim_create_autocmd("TermClose", { buffer = args.buf, callback = function()
								if vim.api.nvim_get_current_buf() == args.buf then vim.cmd.stopinsert() end
							end })
						end,
					})

					dap.listeners.after.event_initialized["dapui_config"] = function()
						by_you = false
						-- A panel closed by hand leaves a layout that cannot open.
						if not pcall(dapui.open, {}) then
							pcall(dapui.close, {})
							dapui.open({})
						end
						require("noethervim.util.notice").teach("debug-console",
							"The program runs in the Console, bottom right. To give it input, go there and press `i`.", "Debugger", {
								{ "<F10>", "next line" },
								{ "<F11>", "step into the call" },
								{ "<F5>", "continue" },
								{ "<S-F5>", "stop, and close the panels (or `" .. require("noethervim.util").shown("<Leader>dT") .. "`)" },
								{ "<C-w><C-d>", "show or hide the panels" },
							})
					end
					-- Not closed when the program ends: its output is in there, and a
					-- run that never stopped has nothing else to show.
					local said = -math.huge
					local function ended(code)
						-- Once: JavaScript's has two sessions for a program.
						if by_you or vim.uv.now() - said < 1000 then return end
						said = vim.uv.now()
						local text = "The program ended" .. (code and code ~= 0 and (" with exit code " .. code) or "")
						if vim.tbl_isempty(require("dap.breakpoints").get()) then
							text = text .. " without reaching a breakpoint.\nPress `<Leader>db` on a line to set one"
						end
						text = text .. "."
						vim.notify(require("noethervim.util").shown(text), vim.log.levels.INFO, { title = "Debugger" })
					end
					dap.listeners.after.event_exited["dapui_config"] = function(session, body)
						if not session.parent then ended(body and body.exitCode) end
					end
					-- The debuggers of Java and JavaScript send only this one. The
					-- others send both, in either order, and the first has the code.
					dap.listeners.after.event_terminated["dapui_config"] = function(session)
						if session.parent then return end
						vim.defer_fn(ended, 200)
					end
				end,
			},
			{
				"theHamsta/nvim-dap-virtual-text",
				-- Loaded by nvim-dap, or by [oV / ]oV through these commands.
				cmd = { "DapVirtualTextEnable", "DapVirtualTextDisable", "DapVirtualTextToggle",
					"DapVirtualTextForceRefresh" },
				-- After the line, not inside it: `let total = 78 = score(...)`
				-- reads as broken code.
				opts = { virt_text_pos = "eol" },
				config = function(_, opts)
					require("nvim-dap-virtual-text").setup(opts)
				end,
			},
			{ "jbyuki/one-small-step-for-vimkind", lazy = true },
			"folke/snacks.nvim",
		},
		lazy = true,
		specs = { { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({
			{ "<leader>d", icon = { icon = require("noethervim.util").icons.debug, color = "red" }, group = "Debug" },
			{ require("noethervim.util").search_leader .. "D", icon = { icon = require("noethervim.util").icons.debug, color = "red" }, group = "Debug" },
		}) }, { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("nvim-dap", vim.list_extend(vim.list_extend(stepping_keys(), {
			{ "<leader>db", function() require("dap").toggle_breakpoint()                          end, desc = "DAP: Toggle Breakpoint" },
			{ "<leader>dD", choose,                                                                     desc = "DAP: Choose What to Debug" },
			{ "<leader>dc", function()
				require("dap").clear_breakpoints()
				vim.notify("Cleared Breakpoints", 2, { title = "Debugger", icon = require("noethervim.util.icons").debug })
			end, desc = "DAP: Clear Breakpoints" },
			{ "<leader>dR", function() require("dap").run_to_cursor()                              end, desc = "DAP: Run to Cursor" },
			{ "<leader>dj", function() require("dap").focus_frame()                                end, desc = "DAP: Jump to Current Frame" },
			{ "<leader>dr", function() require("dap"); vim.cmd("DapVirtualTextForceRefresh") end,      desc = "DAP: Refresh Virtual Text" },
			{ "<leader>di", function() require("dap.ui.widgets").hover()                           end, desc = "DAP: Information" },
			{ "<leader>de", function() require("dapui").eval()                                     end, mode = { "n", "x" }, desc = "DAP: Evaluate" },
			{ "<leader>dE", function() require("dapui").eval(vim.fn.input("Expression > "))        end, desc = "DAP: Evaluate Input" },
			{ "<leader>dC", function() require("dap").set_breakpoint(vim.fn.input("[Condition] > ")) end, desc = "DAP: Conditional Breakpoint" },
			{ "<leader>dl", function() require("dap").set_breakpoint(nil, nil, vim.fn.input("Log point message: ")) end, desc = "DAP: Log Breakpoint" },
			{ "<c-w><c-d>", function() require("dapui").toggle()                                   end, desc = "DAP: Toggle UI" },
			{ "<leader>du", function() require("dapui").toggle()                                   end, desc = "DAP: Toggle UI" },
			{ "<leader>dg", session_report,                                                             desc = "DAP: Report Session" },
			{ "<leader>dp", function() require("dap").pause()                                      end, desc = "DAP: Pause" },
			{ "<leader>dq", quit_session,                                                               desc = "DAP: Quit" },
			{ "<leader>dw", function() require("dapui").elements.watches.add(vim.fn.expand("<cword>")) end, desc = "DAP: Watch Word" },
			{ "<leader>dt", function() require("dap").disconnect()                                 end, desc = "DAP: Disconnect" },
			{ "<leader>dal", function() require("osv").launch({ port = 8086 }) end, desc = "DAP: attach Lua",
				owner = "one-small-step-for-vimkind" },
			-- Snacks pickers over DAP state (see dap_pickers above).
			{ SearchLeader .. "Dc", function() dap_pickers.commands()         end, desc = "[d]ebug [c]ommands" },
			{ SearchLeader .. "DC", function() dap_pickers.configurations()   end, desc = "[d]ebug [C]onfigurations" },
			{ SearchLeader .. "Db", function() dap_pickers.list_breakpoints() end, desc = "[d]ebug [b]reakpoints" },
			{ SearchLeader .. "Dv", function() dap_pickers.variables()        end, desc = "[d]ebug [v]ariables" },
			{ SearchLeader .. "Df", function() dap_pickers.frames()           end, desc = "[d]ebug [f]rames" },
		}), vim.tbl_map(function(row) row.owner = "nvim-dap-virtual-text" return row end,
			require("noethervim.toggles").rows("oV", "<cmd>DapVirtualTextEnable<cr>", "<cmd>DapVirtualTextDisable<cr>",
				"debug virtual text"))), {
			-- The session's status in the statusline while one runs.
			segments = { dap = {
				place = { side = "right", after = "latex.compile" },
				hl = "Debug",
				provider = function()
					local dap = package.loaded.dap
					if not dap or not dap.session() then return nil end
					-- Each call hands out one message of a queue: the last is now.
					local text
					for _ = 1, 12 do text = dap.status() end
					return " " .. text
				end,
				-- Deferred so the click is over before the menu takes the cursor.
				click = function() vim.defer_fn(menu, 50) end,
			} },
		}) } },
		config = function(_, opts)
			local dap = require("dap")
			local ic  = require("noethervim.util.icons")

			require("noethervim.util.mason_install").ensure(opts.mason_install)

			-- The languages you describe in lua/languages/, asked when a
			-- debugger starts: a file written since is there too.
			dap.providers.configs["noethervim.languages"] = function(buf)
				local language, ft = require("noethervim.language"), vim.bo[buf].filetype
				local lang = not language.ours(ft) and not dap.configurations[ft] and language.described(ft)
				if not lang or not lang.debugger then return {} end
				local native = require("noethervim.lib.shared.debug")
				native.codelldb(dap)
				return { native.program(dap, { name = "This program", type = "codelldb" }) }
			end

			-- Highlights for the active stopped line (Visual-bright) and for
			-- ancestor callstack frames. The ancestor bg is derived by blending
			-- Normal toward Visual so it sits between "ignore" and "active stop",
			-- and stays distinct from CursorLine when the cursor lands on it.
			-- Re-applied on ColorScheme so theme switches refresh the blend.
			local function hl_bg(name)
				local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
				if ok and hl and hl.bg then return hl.bg end
			end
			local function blend(base, mix, alpha)
				local r1, g1, b1 = math.floor(base / 65536) % 256, math.floor(base / 256) % 256, base % 256
				local r2, g2, b2 = math.floor(mix  / 65536) % 256, math.floor(mix  / 256) % 256, mix  % 256
				return string.format("#%02x%02x%02x",
					math.floor(r1 + (r2 - r1) * alpha + 0.5),
					math.floor(g1 + (g2 - g1) * alpha + 0.5),
					math.floor(b1 + (b2 - b1) * alpha + 0.5))
			end
			local function apply_dap_highlights()
				vim.api.nvim_set_hl(0, "DapStoppedLine", { link = "Visual", default = true })
				local nbg, vbg = hl_bg("Normal"), hl_bg("Visual")
				if nbg and vbg then
					vim.api.nvim_set_hl(0, "DapCallStackFrame", { bg = blend(nbg, vbg, 0.30), default = true })
				else
					vim.api.nvim_set_hl(0, "DapCallStackFrame", { link = "CursorLine", default = true })
				end
			end
			apply_dap_highlights()
			vim.api.nvim_create_autocmd("ColorScheme", {
				group    = vim.api.nvim_create_augroup("noethervim_dap_highlights", { clear = true }),
				callback = apply_dap_highlights,
			})

			-- texthl uses DiagnosticSign* (not Diagnostic*) so colorscheme
			-- attrs meant for virtual text (italic, bg, underline) don't leak
			-- into the signcolumn glyph. Sign groups are normalized to fg-only
			-- in theme/highlights.lua.
			local signs = {
				Stopped             = { ic.dap_stopped,              "DiagnosticSignWarn",  "DapStoppedLine" },
				Breakpoint          = { ic.dap_breakpoint,           "DiagnosticSignError" },
				BreakpointCondition = { ic.dap_breakpoint_condition, "DiagnosticSignWarn"  },
				BreakpointRejected  = { ic.dap_breakpoint_rejected,  "DiagnosticSignError" },
				LogPoint            = { ic.dap_log_point,            "DiagnosticSignInfo"  },
			}
			for name, sign in pairs(signs) do
				vim.fn.sign_define("Dap" .. name, {
					text   = sign[1],
					texthl = sign[2] or "DiagnosticSignInfo",
					linehl = sign[3],
					numhl  = sign[3],
				})
			end

			require("noethervim.lib.debug.leave").setup(dap)

			-- Joining a program shows nothing until a breakpoint is reached.
			dap.listeners.after.attach["noethervim_joined"] = function(session, err)
				if err or session.parent or not session.config.joins then return end
				vim.notify(("Joined %s. It stops when the program reaches a breakpoint."):format(session.config.joins),
					vim.log.levels.INFO, { title = "Debugger" })
			end

			-- Callstack ghost highlights: fetch the stack on stop, redraw on
			-- frame switches (after.scopes fires whenever current_frame moves),
			-- clear on continue/exit, and paint newly-opened files mid-session.
			dap.listeners.after.event_stopped["noethervim_callstack"] = function(session, body)
				local tid = (body and body.threadId) or session.stopped_thread_id
				if not tid then return end
				session:request("stackTrace", { threadId = tid }, function(err, resp)
					if err or not resp or not session.stopped_thread_id then return end
					callstack_frames = resp.stackFrames or {}
					vim.schedule(callstack_redraw)
				end)
			end
			dap.listeners.after.scopes["noethervim_callstack"] = function()
				if #callstack_frames > 0 then vim.schedule(callstack_redraw) end
			end
			for _, ev in ipairs({ "event_continued", "event_terminated", "event_exited" }) do
				dap.listeners.before[ev]["noethervim_callstack"] = function()
					callstack_frames = {}
					vim.schedule(callstack_clear_all)
				end
			end
			vim.api.nvim_create_autocmd("BufReadPost", {
				group    = vim.api.nvim_create_augroup("noethervim_dap_callstack_bufload", { clear = true }),
				callback = function(args)
					if #callstack_frames == 0 then return end
					local path = vim.api.nvim_buf_get_name(args.buf)
					if path ~= "" then callstack_draw_in_buf(args.buf, path) end
				end,
			})

			vim.api.nvim_create_autocmd("User", {
				group    = vim.api.nvim_create_augroup("noethervim_dap_status", { clear = true }),
				pattern  = "DapProgressUpdate",
				callback = function() vim.cmd.redrawstatus() end,
			})

			-- Lua DAP adapter (one-small-step-for-vimkind). Assigned per key,
			-- never as a whole table: language bundles register their own
			-- adapters from dependency specs, which lazy.nvim loads before this
			-- config runs, so `dap.configurations = {...}` would erase them.
			dap.adapters.nlua = function(callback, config)
				callback({ type = "server", host = config.host or "127.0.0.1", port = config.port or 8086 })
			end
			dap.configurations.lua = {
				{ type = "nlua", request = "attach", name = "Attach to running Neovim instance" },
			}
		end,
	},
}
