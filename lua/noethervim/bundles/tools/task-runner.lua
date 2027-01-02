---@bundle task-runner
---@desc run files and projects, builds and other tasks
---@companion languages
---@about overseer.nvim runs and tracks tasks, compiler.nvim wraps it in a
---       project compiler UI, and <leader>rf and <leader>rp run the current
---       file or the project around it, respecting filetype, project markers
---       and version managers.
---@requires note="your project build tool"
---          why="overseer and compiler.nvim shell out to it"
---          install="make, cargo, latexmk, npm, ... whatever the project uses"
-- NoetherVim bundle: Task Runner
-- Enable with: { import = "noethervim.bundles.tools.task-runner" }
--
-- Provides:
--   overseer.nvim:    task runner  (:OverseerRun, :OverseerToggle)
--   compiler.nvim:    project compiler UI  (:CompilerOpen, :CompilerToggleResults)
--
-- Keymaps:
--   <leader>rf    run the current file
--   <leader>rp    run the project around it (cargo, go.mod, npm, Maven, make)
--   <leader>rw    choose again which program, where a project has several
--   <c-w><c-r>    show or hide the task list and the output

-- What each language runs comes from `noethervim.run`, shared with core's
-- <leader>rc. What is local to this bundle is running it through overseer.
local run, output = require("noethervim.run"), require("noethervim.run.output")

--- Whether a window holds a file, and is no panel.
---@param win integer?
---@return boolean
local function is_code(win)
	return win ~= nil and win ~= 0 and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == ""
		and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
end

--- From the output to your code: the window before, or the one the program
--- was started from when the window before is the task list beside it.
---@param from integer
local function back(from)
	local wins = { vim.fn.win_getid(vim.fn.winnr("#")), from }
	for _, win in ipairs(vim.list_extend(wins, vim.api.nvim_tabpage_list_wins(0))) do
		if is_code(win) and vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
			return vim.api.nvim_set_current_win(win)
		end
	end
	vim.cmd.wincmd("p")
end

--- A file opened from the task list or the output, by `:cc` or `gf`, goes to
--- where your code is, and the panel keeps what it shows.
---@param panel integer  its buffer
local function keep_files_out(panel)
	if vim.b[panel].noethervim_kept then return end
	vim.b[panel].noethervim_kept = true
	vim.api.nvim_create_autocmd("BufLeave", { buffer = panel, callback = function()
		local win = vim.api.nvim_get_current_win()
		vim.schedule(function()
			if not is_code(win) or not vim.api.nvim_buf_is_valid(panel) or vim.api.nvim_get_current_win() ~= win then return end
			local code = vim.iter(vim.api.nvim_tabpage_list_wins(0)):find(function(w) return w ~= win and is_code(w) end)
			if not code then return end
			local file, view = vim.api.nvim_win_get_buf(win), vim.fn.winsaveview()
			vim.api.nvim_win_set_buf(win, panel)
			vim.api.nvim_set_current_win(code)
			vim.api.nvim_win_set_buf(code, file)
			vim.fn.winrestview(view)
			vim.cmd("normal! zv")
		end)
	end })
end

---@class noethervim.OverseerTask  what is used here of overseer's own class
---@field id integer
---@field get_bufnr fun(self): integer?
---@field is_running fun(self): boolean
---@field subscribe fun(self, event: string, fn: function)

--- Put the task's output in the window at the bottom, and the cursor in it
--- when `focus`. overseer's `open_output` component is not used for this:
--- its focus lands in the task list, and the output beside the list stays
--- the one of the task under the list's cursor, so a second run showed the
--- first one's.
---@param task noethervim.OverseerTask
---@param focus boolean
local function show(task, focus)
	local from = vim.api.nvim_get_current_win()
	require("overseer.window").open({ direction = "bottom", enter = false, focus_task_id = task.id })
	-- The event overseer's list sends when its cursor reaches a task; every
	-- output window follows it.
	vim.api.nvim_exec_autocmds("User", { pattern = "OverseerListTaskHover", modeline = false,
		data = { task_id = task.id } })
	local buf = task:get_bufnr()
	if not buf then return end
	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local b = vim.api.nvim_win_get_buf(win)
		if b == buf or vim.bo[b].filetype == "OverseerList" then keep_files_out(b) end
	end
	-- Terminal mode outlives the program, which then reads none of the keys,
	-- `q` included.
	task:subscribe("on_complete", function()
		vim.schedule(function()
			if vim.api.nvim_get_current_buf() == buf and vim.fn.mode() == "t" then vim.cmd.stopinsert() end
		end)
		return true
	end)
	vim.keymap.set("n", "q", function()
		if task:is_running() then
			vim.notify("Still running. Press `<C-w>p` to go back to your code, `<C-w><C-r>` to hide this.")
			return
		end
		back(from)
		require("overseer").close()
	end, { buffer = buf, desc = "Close the output" })
	for _, lhs in ipairs({ "<C-w>p", "<C-w><C-p>" }) do
		vim.keymap.set("n", lhs, function() back(from) end, { buffer = buf, desc = "Back to your code" })
	end
	if not focus then return end
	local win = vim.fn.win_findbuf(buf)[1]
	if win then
		vim.api.nvim_set_current_win(win)
		if task:is_running() then vim.cmd.startinsert() end
		require("noethervim.util.notice").teach("run-focus", "You are typing into the program.", "Run", {
			{ "<Esc><Esc><C-w>p", "back to your code" },
			{ "q", "close it, when it has ended" },
			{ "<C-w><C-r>", "show or hide the output" },
		})
	end
end

--- The programs started from here that still run, and what each is called.
local running = {} ---@type { task: table, name: string }[]

--- The ones whose output no window shows: nothing else says they run.
---@return { task: table, name: string }[]
local function hidden()
	return vim.tbl_filter(function(p)
		local buf = p.task:get_bufnr()
		return not buf or #vim.fn.win_findbuf(buf) == 0
	end, running)
end

---@param task table
---@param name string
local function follow(task, name)
	local this = { task = task, name = name }
	running[#running + 1] = this
	for _, event in ipairs({ "on_complete", "on_dispose" }) do
		task:subscribe(event, function()
			running = vim.tbl_filter(function(p) return p ~= this end, running)
			vim.schedule(function() vim.cmd.redrawstatus({ bang = true }) end)
			return true
		end)
	end
end

---@param r noethervim.Run
local function launch(r)
	local task = require("overseer").new_task({
		name = r.name,
		cmd  = r.cmd,
		cwd  = r.cwd,
		components = {
			"default",
			{ "on_complete_notify", statuses = { "SUCCESS", "FAILURE" } },
			-- Running it again replaces the run before, one still going included:
			-- a second server would find its port taken.
			{ "unique", replace = true },
		},
	})
	local lines, address = {}, nil ---@type string[], string?
	task:subscribe("on_output_lines", function(_, new)
		vim.list_extend(lines, new)
		-- A server's output is endless, and its last words are what counts.
		if #lines > 4000 then lines = vim.list_slice(lines, #lines - 2000) end
		if not address then
			address = output.address_in(new)
			if address then run.served[r.cwd] = address end
		end
	end)
	task:subscribe("on_complete", function()
		if run.served[r.cwd] == address then run.served[r.cwd] = nil end
		return true
	end)
	task:subscribe("on_complete", function(_, status)
		if status ~= "FAILURE" then return true end
		vim.schedule(function()
			local items, first = output.errors(lines, r.ft, r.cwd, r.root)
			if not first then return end
			vim.fn.setqflist({}, " ", { title = r.name, items = items, idx = first })
			local at = items[first]
			local place = ("%s, line %d"):format(vim.fs.basename(vim.api.nvim_buf_get_name(at.bufnr)), at.lnum)
			local what = vim.split(vim.trim(at.text), "\n")[1]
			vim.notify(what ~= "" and ("%s: %s\nRun `:cc` to go there."):format(place, what) or ("Error in %s. Run `:cc` to go there."):format(place),
				vim.log.levels.WARN, { title = r.name })
		end)
		return true
	end)
	if r.busy then
		local done = require("noethervim.statusline.busy").start(r.busy, function() show(task, true) end)
		for _, event in ipairs({ "on_complete", "on_dispose" }) do
			task:subscribe(event, function() done() return true end)
		end
	else
		follow(task, vim.fs.basename(vim.trim(r.takes or r.name:gsub("^Run ", ""):gsub("^project ", ""))))
	end
	task:start()
	show(task, r.focus)
end

run.launch, run.serve = launch, launch

return {
	{
		"stevearc/overseer.nvim",
		cmd  = { "OverseerRun", "OverseerToggle" },
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("overseer.nvim", {
			{ "<leader>rf", function() run.start("file", launch) end,    desc = "Run this [f]ile" },
			{ "<leader>rp", function() run.start("project", launch) end, desc = "Run this [p]roject" },
			{ "<leader>rw", function() run.which(launch) end,            desc = "Run: choose [w]hich program" },
			{ "<c-w><c-r>", "<cmd>OverseerToggle<cr>",            desc = "Task list and output" },
		}, {
			segments = { ["run.hidden"] = {
				place = { side = "right" },
				hl = "DiagnosticOk",
				provider = function()
					local there = hidden()
					if #there == 0 then return nil end
					return "▶ " .. (#there == 1 and there[1].name or #there .. " running") .. " "
				end,
				click = function()
					local there = hidden()
					vim.schedule(function() if #there > 0 then show(there[#there].task, true) end end)
				end,
			} },
		}) } },
		opts = {
			task_list = {
				keymaps = {
					-- defaults use <C-j>/<C-k> which conflict with window navigation
					["<C-j>"] = false,
					["<C-k>"] = false,
					["<C-d>"] = "keymap.scroll_output_down",
					["<C-u>"] = "keymap.scroll_output_up",
				},
			},
		},
	},

	-- compiler.nvim: we use a small Chiarandini/compiler.nvim fork that rebases
	-- the upstream PR #77 ("native nvim `vim.ui.select` support"). Upstream
	-- hard-requires telescope for its picker; PR #77 adds a vim.ui.select
	-- fallback that snacks intercepts, so :CompilerOpen works telescope-free.
	-- When upstream merges PR #77, switch back to "Zeioth/compiler.nvim".
	{
		"Chiarandini/compiler.nvim",
		cmd          = { "CompilerOpen", "CompilerToggleResults", "CompilerRedo" },
		dependencies = { "stevearc/overseer.nvim" },
		opts         = {},
	},
}
