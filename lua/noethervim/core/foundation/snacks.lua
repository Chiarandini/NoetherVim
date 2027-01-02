-- NoetherVim plugin: snacks.nvim (pickers, notifier, input, scroll)
-- The dashboard, indent guides and lazygit are units of their own.
---@module "snacks"

--- A key opening a picker verb (noethervim.pick), whichever engine serves it.
local pick = require("noethervim.pick").row

--- The verb's opts for a project-scoped key: the git root, named in the title.
---@param label string
local function project(label)
	return function()
		local root = require("noethervim.pick").root()
		return { cwd = root, title = label .. " (" .. vim.fn.fnamemodify(root, ":t") .. ")" }
	end
end

--- File yanked for paste in the browse picker (persists across opens).
local _browse_yanked = nil

--- Title for the picker's key-list overlay, which has no other affordance
--- telling you how to get rid of it again.
local help_title = " <F1> or <Esc> to close "

--- Create an empty file at `path`, never touching one that exists.
---@param path string
---@return boolean? ok, string? err
local function create_file(path)
	local fd, err = vim.uv.fs_open(path, "wx", 420)
	if not fd then return nil, err end
	return vim.uv.fs_close(fd)
end

--- Rename `from` to `to`, never over another file. On a file system that
--- ignores case, a change of case finds the file itself there.
---@param from string
---@param to string
---@return boolean? ok, string? err
local function rename_file(from, to)
	local there, here = vim.uv.fs_lstat(to), vim.uv.fs_lstat(from)
	if there and not (here and there.ino == here.ino and there.dev == here.dev) then
		return nil, "already exists: " .. to
	end
	return vim.uv.fs_rename(from, to)
end

--- Navigate the browse picker into a new directory.
--- Used by the `browse` source defined in opts.picker.sources below.
local function browse_navigate(picker, dir)
	picker:set_cwd(dir)
	picker.input:set("")
	picker.list:set_target()
	picker.title = vim.fn.fnamemodify(dir, ":~")
	picker:find()
	picker:update_titles()
end

--- Open a file from the browse picker in the given split command,
--- or open Oil in that split if the item is a directory.
local function browse_open(cmd)
	return function(picker)
		local item = picker:current()
		if not item then return end
		if item.dir then
			picker:close()
			vim.cmd(cmd)
			require("oil").open(item.file)
		else
			require("snacks.picker.actions").jump(picker, item, { cmd = cmd })
		end
	end
end

--- Read one notification's full text in a float. Sized to the message and
--- capped at 60% of the editor, with the border and title carrying the
--- notifier's own per-level colours. Takes a `snacks.notifier.Notif`, whose
--- type is only resolvable when snacks is installed.
local function open_notification(notif)
	local lines = vim.split(notif.msg, "\n", { plain = true })
	local width = math.floor(vim.o.columns * 0.7)

	-- Wrapped lines still cost a row each, so measure the display width
	-- rather than counting newlines.
	local rows = 0
	for _, line in ipairs(lines) do
		rows = rows + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / width))
	end

	local Level = notif.level:sub(1, 1):upper() .. notif.level:sub(2)
	local title = vim.tbl_filter(function(part) return part ~= "" end, {
		vim.trim(notif.icon),
		(notif.title and notif.title ~= "") and notif.title or Level,
		os.date("%H:%M", notif.added),
	})

	Snacks.win({
		text       = lines,
		-- `ft` only drives treesitter here; `scratch_ft` is the real
		-- filetype, so markdown highlighting costs us no ftplugin.
		ft         = notif.ft or "markdown",
		scratch_ft = "noethervim-notification",
		title      = " " .. table.concat(title, "  ") .. " ",
		title_pos  = "center",
		border     = "rounded",
		enter      = true,
		width      = width,
		height     = math.min(rows, math.floor(vim.o.lines * 0.6)),
		wo = {
			wrap           = true,
			linebreak      = true,
			spell          = false,
			number         = false,
			relativenumber = false,
			signcolumn     = "no",
			conceallevel   = 3,
			winhighlight   = table.concat({
				"Normal:SnacksNormal",
				"NormalNC:SnacksNormalNC",
				"FloatBorder:SnacksNotifierBorder" .. Level,
				"FloatTitle:SnacksNotifierTitle" .. Level,
			}, ","),
		},
	})
end

--- Say how a notification is closed, while the cursor is in it: a click puts
--- it there, and nothing else tells which key gets you out. The footer snacks
--- gave it, how many lines are hidden, is back when you leave.
local function name_close_key()
	local group = vim.api.nvim_create_augroup("noethervim_notification_footer", { clear = true })
	local before = {} ---@type table<integer, { footer: any, footer_pos: string? }>
	vim.api.nvim_create_autocmd("WinEnter", {
		group = group,
		callback = function()
			local win = vim.api.nvim_get_current_win()
			local config = vim.api.nvim_win_get_config(win)
			if vim.bo.filetype ~= "snacks_notif" or not config.border or config.border == "none" then return end
			before[win] = { footer = config.footer or "", footer_pos = config.footer_pos }
			vim.api.nvim_win_set_config(win, { footer = " q  close ", footer_pos = "right" })
		end,
	})
	vim.api.nvim_create_autocmd("WinLeave", {
		group = group,
		callback = function()
			local win = vim.api.nvim_get_current_win()
			local was = before[win]
			before[win] = nil
			-- It may be closing.
			if was then pcall(vim.api.nvim_win_set_config, win, { footer = was.footer, footer_pos = was.footer_pos or "right" }) end
		end,
	})
end

--- snacks sizes the list of a `vim.ui.select` as a part of the screen and does
--- not round it, which Neovim refuses: on a screen of 16 to 18 rows every
--- question ended in an error.
local function whole_rows()
	local select = require("snacks.picker.select")
	local stock = select.select
	select.select = function(items, opts, on_choice)
		opts = opts or {}
		if not (opts.snacks and opts.snacks.layout) then
			opts = vim.tbl_extend("force", opts, { snacks = vim.tbl_extend("force", opts.snacks or {}, { layout = { config = function(layout)
				for _, box in ipairs(layout.layout) do
					if box.win == "list" and not box.height then
						box.height = math.max(math.min(#items, math.floor(vim.o.lines * 0.8) - 10), 2)
					end
				end
			end } }) })
		end
		return stock(items, opts, on_choice)
	end
end

--- Advertise `<F1>` on every picker.
---
--- The key is bound globally, so it works in all of them, but only the few
--- pickers that build a footer for their own keys ever said so -- meet it on
--- the bundles picker and you have no reason to think it works on
--- `SearchLeader+ff`.
---
--- The title rather than a footer, because a footer needs a window edge to
--- draw on and the layouts disagree about having one: `default` borders its
--- whole box, `ivy` borders only the top and puts the title there. A hint
--- that appears in some pickers and not others by accident of layout is
--- worse than the inconsistency it was meant to fix. Every layout has a
--- `{title}` slot, and the flags already render beside it.
---
--- Walks a copy, so the shipped presets are left alone for anyone who
--- overrides `layouts` themselves, and matches on `{title}` rather than a
--- fixed path so a preset added upstream is covered without a change here.
local function layouts_with_help_hint()
	local function patch(node)
		if type(node) ~= "table" then return node end
		local out = {}
		for k, v in pairs(node) do
			if k == "title" and type(v) == "string" and v:find("{title}", 1, true) then
				out[k] = v .. "  (<f1> help)"
			else
				out[k] = patch(v)
			end
		end
		return out
	end

	local ok, presets = pcall(require, "snacks.picker.config.layouts")
	if not ok then return nil end
	local patched = {}
	for name, preset in pairs(presets) do
		patched[name] = patch(preset)
	end
	return patched
end

--- Name what `<CR>` will do, in the prompt, when it is not the obvious
--- thing.
---
--- Pressing enter in a picker is a commitment, and for most of them it is
--- the guessable one: open the file, jump to the line. For a couple of dozen
--- it is not -- the registers picker copies, `git_branches` checks out,
--- `undo` restores -- and there is no way to know before pressing, which
--- makes those pickers ones you back out of rather than use.
---
--- The prompt rather than the title, which already carries the source, the
--- live flag, the toggles and the help hint. The prompt sits at the point of
--- commitment, renders in every layout, and is empty space today.
---
--- Only when the action is not a jump: labelling 41 file-and-line pickers
--- "open" would bury the two dozen that say something.
---
--- Derived from snacks' own source table rather than listed here, so a
--- source added or re-pointed upstream is described correctly without an
--- edit, the same way the completion source reads colorschemes at runtime.
local function prompts_naming_confirm()
	--- `item_action` and `jump` are the generic "do the obvious thing"
	--- actions; `close` as a whole confirm means the picker only shows.
	local uninformative = { jump = true, item_action = true }

	--- Sources whose action is worth naming but whose name is not.
	---
	--- Deriving from snacks' own table covers the two dozen that name their
	--- action honestly, and misses the ones that route through the generic
	--- `item_action` dispatcher or through a function we wrote ourselves --
	--- neither of which has a name to read. `undo` is the case that matters:
	--- `<CR>` there restores a buffer state, which is neither a jump nor
	--- guessable, and it said nothing at all.
	---
	--- This is the small version of the "actions should carry their own
	--- name" idea. Keeping it to a table here, rather than reshaping snacks'
	--- action objects, means the fix lives entirely in our layer and a
	--- source that starts naming itself upstream simply stops needing an
	--- entry.
	local named = {
		undo          = "restore",
		notifications = "read",
	}

	local function label(confirm)
		if type(confirm) == "table" then
			for _, name in ipairs(confirm) do
				if type(name) == "string" and name ~= "close" then
					confirm = name
					break
				end
			end
		end
		if type(confirm) ~= "string" or uninformative[confirm] then return nil end
		return (confirm:gsub("_", " "))
	end

	local ok, sources = pcall(require, "snacks.picker.config.sources")
	if not ok then return {} end
	local out = {}
	for name, src in pairs(sources) do
		local text = named[name] or label(src.confirm)
		if text then out[name] = { prompt = text .. "  " } end
	end
	-- Sources this file defines itself are not in snacks' table at all.
	for name, text in pairs(named) do
		if not out[name] then out[name] = { prompt = text .. "  " } end
	end
	return out
end

local SearchLeader = require("noethervim.util").search_leader

--- snacks.scope's `ii` / `ai` and `[i` / `]i`, with the settings its own keys
--- have.
---@param opts table
local function scope_object(opts)
	return function()
		Snacks.scope.textobject(vim.tbl_extend("force",
			{ min_size = 2, cursor = false, treesitter = { blocks = { enabled = false } } }, opts))
	end
end

---@param bottom boolean
local function scope_edge(bottom)
	return function()
		Snacks.scope.jump({ min_size = 1, bottom = bottom, cursor = false, edge = true,
			treesitter = { blocks = { enabled = false } } })
	end
end

return {
	"folke/snacks.nvim",
	version = "*",
	priority = 1000,
	lazy = false,
	-- Type provided by snacks.nvim itself; visible to lazydev users, not to
	-- standalone --check (snacks path is install-location-specific).
	---@diagnostic disable-next-line: undefined-doc-name
	---@type snacks.Config
	opts = {
		-- ── Explorer / Pickers ─────���──────────────────────────────────
		explorer = {
			enabled = true,
			replace_netrw = false,
		},
		input = { enabled = true },
		scope = { keys = {
			textobject = { ii = false, ai = false },
			jump = { ["[i"] = false, ["]i"] = false },
		} },
		picker = {
			enabled = true,
			layout = "default",
			sources = {
				explorer = {
					layout = { layout = { position = "right" } },
				},
				-- ── Browse: file browser source ─────────────────────────
				-- Replaces telescope-file-browser. Fuzzy-search one
				-- directory at a time; <CR> enters dirs or opens files.
				-- Override any setting in a user spec via:
				--   opts.picker.sources.browse
				--
				-- Keys (insert):
				--   <C-h> go up    <C-v> vsplit  <C-s> split  <C-t> tab
				--   <C-a> create   <C-r> rename  <C-d> delete
				--   <C-y> yank file (for paste)  <C-p> yank path
				--   <S-CR> create file from search text and open it
				-- Keys (normal / list):
				--   <BS> go up  a create  r rename  d delete  c copy
				--   y yank file   p paste yanked    Y yank path
				-- Dirs open in Oil when split/vsplit/tab is used.
				browse = {
					layout = "ivy",
					format = "file",

					finder = function(_, ctx)
						local dir = ctx:cwd()
						local items = {}
						local handle = vim.uv.fs_scandir(dir)
						if not handle then return items end
						while true do
							local name, type = vim.uv.fs_scandir_next(handle)
							if not name then break end
							if name:sub(1, 1) ~= "." then
								items[#items + 1] = {
									text = name,
									file = vim.fs.joinpath(dir, name),
									dir  = (type == "directory"),
								}
							end
						end
						table.sort(items, function(a, b)
							if a.dir ~= b.dir then return a.dir end
							return a.text < b.text
						end)
						return items
					end,

					confirm = function(picker, item, action)
						if not item then return end
						if item.dir then
							browse_navigate(picker, item.file)
						else
							require("snacks.picker.actions").jump(picker, item, action)
						end
					end,

					actions = {
						browse_parent = function(picker)
							local parent = vim.fs.dirname(picker:cwd())
							if parent ~= picker:cwd() then browse_navigate(picker, parent) end
						end,
						browse_vsplit  = browse_open("vsplit"),
						browse_split   = browse_open("split"),
						browse_tab     = browse_open("tabnew"),
						browse_create_open = function(picker)
							local text = vim.api.nvim_buf_get_lines(picker.input.win.buf, 0, 1, false)[1] or ""
							if text == "" then return end
							local path = vim.fs.joinpath(picker:cwd(), text)
							vim.fn.mkdir(vim.fs.dirname(path), "p")
							create_file(path)
							picker:close()
							vim.cmd.edit(vim.fn.fnameescape(path))
						end,
						browse_create = function(picker)
							vim.ui.input({ prompt = "New (end with / for dir): " }, function(name)
								if not name or name == "" then return end
								local path = vim.fs.joinpath(picker:cwd(), name)
								if name:sub(-1) == "/" then
									vim.fn.mkdir(path, "p")
								else
									vim.fn.mkdir(vim.fs.dirname(path), "p")
									local ok, err = create_file(path)
									if not ok then vim.notify(err, vim.log.levels.WARN) end
								end
								picker:find()
							end)
						end,
						browse_delete = function(picker)
							local item = picker:current()
							if not item or not item.file then return end
							vim.ui.input({ prompt = "Delete " .. vim.fn.fnamemodify(item.file, ":t") .. "? [y/N] " }, function(a)
								if a ~= "y" then return end
								vim.fn.delete(item.file, item.dir and "rf" or "")
								picker:find()
							end)
						end,
						browse_rename = function(picker)
							local item = picker:current()
							if not item or not item.file then return end
							vim.ui.input({ prompt = "Rename: ", default = vim.fn.fnamemodify(item.file, ":t") }, function(name)
								if not name or name == "" then return end
								local ok, err = rename_file(item.file, vim.fs.joinpath(picker:cwd(), name))
								if not ok then vim.notify(err, vim.log.levels.WARN) end
								picker:find()
							end)
						end,
						browse_copy = function(picker)
							local item = picker:current()
							if not item or not item.file then return end
							vim.ui.input({ prompt = "Copy to: ", default = vim.fn.fnamemodify(item.file, ":t") }, function(name)
								if not name or name == "" then return end
								local ok, err = vim.uv.fs_copyfile(item.file, vim.fs.joinpath(picker:cwd(), name), { excl = true })
								if not ok then vim.notify(err, vim.log.levels.WARN) end
								picker:find()
							end)
						end,
						browse_yank_file = function(picker)
							local item = picker:current()
							if not item or not item.file then return end
							_browse_yanked = item.file
							vim.notify(vim.fn.fnamemodify(item.file, ":t"), vim.log.levels.INFO, { title = "Yanked file" })
						end,
						browse_paste = function(picker)
							if not _browse_yanked then
								return vim.notify("Nothing yanked", vim.log.levels.WARN, { title = "Browse" })
							end
							local name = vim.fn.fnamemodify(_browse_yanked, ":t")
							local dest = vim.fs.joinpath(picker:cwd(), name)
							if vim.uv.fs_stat(dest) then
								return vim.notify(name .. " already exists", vim.log.levels.WARN, { title = "Browse" })
							end
							vim.uv.fs_copyfile(_browse_yanked, dest)
							vim.notify(name, vim.log.levels.INFO, { title = "Pasted" })
							picker:find()
						end,
						browse_yank_path = function(picker)
							local item = picker:current()
							if not item or not item.file then return end
							vim.fn.setreg("+", item.file)
							vim.notify(vim.fn.fnamemodify(item.file, ":~"), vim.log.levels.INFO, { title = "Yanked path" })
						end,
					},

					win = {
						input = {
							keys = {
								["<C-h>"] = { "browse_parent", mode = { "i" },      desc = "parent dir" },
								["<C-v>"] = { "browse_vsplit", mode = { "i" },      desc = "vsplit" },
								["<C-s>"] = { "browse_split",  mode = { "i" },      desc = "split" },
								["<C-t>"] = { "browse_tab",    mode = { "i" },      desc = "tab" },
								["<C-a>"] = { "browse_create", mode = { "i" },      desc = "create" },
								["<C-r>"] = { "browse_rename", mode = { "i" },      desc = "rename" },
								["<C-d>"] = { "browse_delete",      mode = { "i" },      desc = "delete" },
								["<S-CR>"] = { "browse_create_open", mode = { "i" },      desc = "create & open" },
								["<C-y>"] = { "browse_yank_file",    mode = { "i" },      desc = "yank file" },
								["<C-p>"] = { "browse_yank_path",   mode = { "i" },      desc = "yank path" },
							},
						},
						list = {
							keys = {
								["<BS>"]  = { "browse_parent", desc = "parent dir" },
								["<C-v>"] = { "browse_vsplit", desc = "vsplit" },
								["<C-s>"] = { "browse_split",  desc = "split" },
								["<C-t>"] = { "browse_tab",    desc = "tab" },
								["a"]     = { "browse_create",  desc = "create" },
								["r"]     = { "browse_rename",  desc = "rename" },
								["d"]     = { "browse_delete",  desc = "delete" },
								["c"]     = { "browse_copy",    desc = "copy" },
								["y"]     = { "browse_yank_file", desc = "yank file" },
								["p"]     = { "browse_paste",     desc = "paste file" },
								["Y"]     = { "browse_yank_path", desc = "yank path" },
							},
						},
					},
				},
				-- ── Notifications ───────────────────────────────────────
				-- snacks' <CR> only closes the picker, so anything longer
				-- than the preview pane is gone the moment you act on it.
				-- Open the message in a float instead.
				notifications = {
					confirm = function(picker, item)
						picker:close()
						if not item then return end
						vim.schedule(function() open_notification(item.item) end)
					end,
				},
			},
			actions = {
				-- ── <S-CR> on a non-location item ───────────────────────
				-- `<S-CR>` is the one key that names `jump` directly; every
				-- other open-it-somewhere key routes through the source's
				-- `confirm`. A source whose items are not locations --
				-- `select` (what `vim.ui.select` becomes), the notifications
				-- source above, icons, registers, undo -- therefore has no
				-- way to shield it, and snacks' jump hits
				-- `assert(..., "Either item.buf or item.file is required")`
				-- on an item carrying neither.
				--
				-- Falling back to the source's own `confirm` keeps the key's
				-- intent: `pick_win` has already pointed `picker.main` at the
				-- chosen window, and `confirm` closes the picker back into
				-- that window before acting -- so <S-CR> still means "act in
				-- the window I pick". Items that do carry a file or buf keep
				-- the real jump.
				jump = function(picker, item, action)
					if item and (item.file or item.buf) then
						return require("snacks.picker.actions").jump(picker, item, action)
					end
					return picker:action("confirm")
				end,
				-- The help overlay is not focusable, so <Esc> is still handled by the
				-- input window and would close the whole picker out from under it.
				dismiss_help = function(picker)
					for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
						if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "snacks_win_help" then
							return vim.api.nvim_win_close(win, true)
						end
					end
					picker:close()
				end,
				-- The overlay's dismiss keys are not written down anywhere else, and
				-- its "top" border can carry a title but not a footer.
				help_input = function(picker)
					picker.input.win:toggle_help({ win = { title = help_title, title_pos = "center" } })
				end,
				help_list = function(picker)
					picker.list.win:toggle_help({ win = { title = help_title, title_pos = "center" } })
				end,
				-- <c-o> on any file in any picker opens Oil in that file's parent dir.
				-- If a floating Oil window is already open, navigates it there instead of
				-- opening a new buffer -- keeps the float as the "active" Oil pane.
				open_oil_dir = function(picker)
					local item = picker:current()
					if not item then return end
					local path = item.file or item.dir
					if not path then return end
					local dir = vim.fn.fnamemodify(path, ":h")
					picker:close()
					-- Find an existing floating Oil window to reuse
					local oil_float_win = nil
					for _, winid in ipairs(vim.api.nvim_list_wins()) do
						local cfg = vim.api.nvim_win_get_config(winid)
						if cfg.relative ~= "" then
							local buf = vim.api.nvim_win_get_buf(winid)
							if vim.bo[buf].filetype == "oil" then
								oil_float_win = winid
								break
							end
						end
					end
					if oil_float_win then
						vim.api.nvim_set_current_win(oil_float_win)
					end
					require("oil").open(dir)
				end,
			},
			win = {
				input = {
					keys = {
						["<c-o>"] = { "open_oil_dir", mode = { "i", "n" }, desc = "open Oil in file dir" },
						["<esc>"] = { "dismiss_help",  mode = { "i", "n" }, desc = "close help, else picker" },
						["<f1>"]  = { "help_input", mode = { "i", "n" }, desc = "toggle picker keys" },
					},
				},
				list = {
					keys = {
						["<esc>"] = { "dismiss_help",      desc = "close help, else picker" },
						["<f1>"]  = { "help_list",  desc = "toggle picker keys" },
					},
				},
			},
		},
		notifier = { enabled = true },
		-- snacks cuts a long line short, and what to do about a problem comes
		-- last. It sizes the window without knowing of 'linebreak'.
		styles = { notification = { wo = { wrap = true, linebreak = false } } },
		notify   = { enabled = true },
		quickfile = { enabled = true },
		-- ── Scroll animation ───────────��──────────────────────────────
		scroll = {
			enabled = false, -- scroll animation can jitter on fast repeated keystrokes
			animate = {
				duration = { step = 15, total = 50 },
				easing = "linear",
			},
			animate_repeat = {
				delay = 100,
				duration = { step = 5, total = 25 },
				easing = "linear",
			},
			filter = function(buf)
				return vim.g.snacks_scroll ~= false
					and vim.b[buf].snacks_scroll ~= false
					and vim.bo[buf].buftype ~= "terminal"
			end,
		},
	},
	-- Distro keys as rows: mapped once at startup, after your files never.
	specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("snacks.nvim", {
		-- ── Indent scope ──────────────────────────────────────────────────
		-- snacks.scope's own keys, which it would map at UIEnter, over yours
		-- (`opts.scope.keys` above turns them off).
		{ "ii", scope_object({ edge = false }), mode = { "x", "o" }, silent = true, desc = "inner scope" },
		{ "ai", scope_object({}),               mode = { "x", "o" }, silent = true, desc = "full scope" },
		{ "[i", scope_edge(false), mode = { "n", "x", "o" }, silent = true, set = "remaps", desc = "jump to top edge of scope" },
		{ "]i", scope_edge(true),  mode = { "n", "x", "o" }, silent = true, set = "remaps", desc = "jump to bottom edge of scope" },

		-- ── Window / UI panels ────────────────────────────────────────────
		{ "<c-w><c-e>", function() Snacks.explorer() end, desc = "file explorer (snacks)" },
		{
			"<c-w><c-p>",
			function() Snacks.picker() end,
			desc = "Open snacks picker",
		},
		{
			"<c-w><c-b>",
			function() Snacks.scratch() end,
			desc = "Toggle Scratch Buffer",
			mode = { "n", "i", "t" },
		},
		{
			SearchLeader .. "<c-b>",
			function() Snacks.scratch.select() end,
			desc = "Select Scratch Buffer",
		},

		-- ── Global actions ────────────────────────────────────────────────
		{
			"<leader>N",
			function()
				Snacks.win({
					file = vim.api.nvim_get_runtime_file("doc/news.txt", false)[1],
					width = 0.6,
					height = 0.6,
					wo = {
						spell = false,
						wrap = false,
						signcolumn = "yes",
						statuscolumn = " ",
						conceallevel = 3,
					},
				})
			end,
			desc = "Neovim News",
		},

		-- ── Fuzzy navigation (SearchLeader) ────────────────────────────────
		-- Convention: keys ending in `p` are project-scoped variants.

		-- File browser: fuzzy search + directory traversal (<BS> to go up, a/r/d/c for file ops)
		{ SearchLeader .. "<space>", function()
			Snacks.picker.browse({ title = vim.fn.fnamemodify(vim.fn.getcwd(), ":~") })
		end, desc = "file browser" },
		-- Recent files
		pick(SearchLeader .. "fo", "recent", { args = { title = "Recent Files" }, desc = "[f]ind [o]ld files (recent files)" }),
		-- register (recent deleted)
		{ SearchLeader .. "fr", function() Snacks.picker.registers({ title = "Recently Deleted" })        end, desc = "[f]ind [r]egisters" },
		-- Notifications
		{ SearchLeader .. "fn", function() Snacks.picker.notifications({ title = "Notifications" }) end, desc = "[f]ind [n]otifications" },
		-- Project files (git root)
		pick(SearchLeader .. "fp", "files", { args = project("Project Files"), desc = "[f]ind [p]roject files" }),
		-- Find files
		pick(SearchLeader .. "ff", "files", { desc = "[f]ind [f]iles" }),
		-- Current buffer fuzzy find
		{ SearchLeader .. "/",  function() Snacks.picker.lines({ title = "Buffer Lines" })    end, desc = "fuzzy search current buffer" },
		-- Command history (in cmdline)
		{ "<c-s-f>",   function() Snacks.picker.command_history() end, mode = { "c" }, desc = "command history" },
		-- find [b]uffer
		pick(SearchLeader .. "fb", "buffers", { args = { title = "Buffers" }, desc = "[f]ind [b]uffer" }),
		-- find [T]ab
		{ SearchLeader .. "fT", function()
			local items = {}
			for i, tab in ipairs(require("noethervim.tabs").list()) do
				local win = vim.api.nvim_tabpage_get_win(tab.tabpage)
				items[i] = {
					text = tab.nr .. " " .. tab.label,
					tab = tab,
					buf = vim.api.nvim_win_get_buf(win),
					pos = vim.api.nvim_win_get_cursor(win),
				}
			end
			Snacks.picker({
				title = "Tabs",
				items = items,
				preview = "file",
				format = function(item)
					return {
						{ item.tab.current and "▸ " or "  ", "SnacksPickerLabel" },
						{ ("%2d  "):format(item.tab.nr), "SnacksPickerIdx" },
						{ item.tab.label },
						{ item.tab.modified and " ●" or "", "DiagnosticWarn" },
					}
				end,
				confirm = function(picker, item)
					picker:close()
					if item then require("noethervim.tabs").go(item.tab.tabpage) end
				end,
			})
		end, desc = "[f]ind [T]ab" },
		-- find [m]ark
		{ SearchLeader .. "fm", function() Snacks.picker.marks({ title = "Marks" })    end, desc = "[f]ind [m]ark" },
		-- find [h]elp
		{ SearchLeader .. "fh", function() Snacks.picker.help({ title = "Help Tags" })     end, desc = "[f]ind [h]elp tags" },
		-- find [c]ommands
		{ SearchLeader .. "fc", function() Snacks.picker.commands({ title = "Commands" }) end, desc = "[f]ind [c]ommands" },
		-- find [k]eymaps
		{ SearchLeader .. "fk", function() Snacks.picker.keymaps({ title = "Keymaps" })  end, desc = "[f]ind [k]eymaps" },
		-- find [u]ndo history
		{ SearchLeader .. "fu", function() Snacks.picker.undo({ title = "Undo History" }) end, desc = "[f]ind [u]ndo" },
		-- find [t]odo's
		{ SearchLeader .. "ft", function() Snacks.picker.todo_comments({ title = "Todo Comments" }) end, desc = "[f]ind [t]odo's", owner = "todo-comments.nvim" },
		-- [C]olorscheme
		{ SearchLeader .. "C",  function() Snacks.picker.colorschemes({ title = require("noethervim.theme").picker_title() }) end, desc = "[C]olorscheme" },
		-- [R]esume last picker
		pick(SearchLeader .. "r", "resume", { desc = "[R]esume" }),

		-- ── Grep ──────────────────────────────────────────────────────────
		-- SearchLeader+go (grep obsidian) lives in lua/plugins/
		{ SearchLeader .. "gC", function() Snacks.picker.grep({ cwd = vim.fn.stdpath("config"),               title = "Grep Configuration" }) end, desc = "[g]rep [C]onfiguration" },
		{ SearchLeader .. "gc", function() Snacks.picker.grep({ cwd = vim.fn.stdpath("config") .. "/lua/",    title = "Grep Config Lua" }) end, desc = "[g]rep [c]onfig lua" },
		{ SearchLeader .. "gs", function() Snacks.picker.grep({ cwd = vim.fn.stdpath("config") .. "/LuaSnip/", title = "Grep Snippets" }) end, desc = "[g]rep [s]nippets" },
		pick(SearchLeader .. "gg", "grep", { args = { title = "Grep" }, desc = "grep current directory" }),
		pick(SearchLeader .. "gp", "grep", { args = project("Grep Project"), desc = "[g]rep [p]roject" }),
		pick(SearchLeader .. "gw", "grep_word", { args = { title = "Grep Word" }, mode = { "n", "x" },
			desc = "[g]rep the [w]ord under the cursor, or the selection" }),

		-- ── LSP ──────────────────────────────────────────────────────────
		{ SearchLeader .. "lr", function() Snacks.picker.lsp_references({ title = "LSP References" })         end, desc = "[l]sp [r]eferences" },
		{ SearchLeader .. "ld", function() Snacks.picker.lsp_definitions({ title = "LSP Definitions" })        end, desc = "[l]sp [d]efinitions" },
		{ SearchLeader .. "lo", function() Snacks.picker.lsp_symbols({ title = "LSP Symbols" })            end, desc = "[l]sp [o]utline" },
		{ SearchLeader .. "lp", function() Snacks.picker.lsp_workspace_symbols({ title = "LSP Workspace Symbols" })  end, desc = "[l]sp [p]roject symbols" },

		-- ── Git ──────────────────────────────────────────────────────────
		{ SearchLeader .. "fG", function() Snacks.picker.git_status({ title = "Git Changes" })    end, desc = "[f]ind [G]it changes" },
		{ SearchLeader .. "Gc", function() Snacks.picker.git_log({ title = "Git Commits" })       end, desc = "[G]it [c]ommits" },
		{ SearchLeader .. "Gf", function() Snacks.picker.git_files({ title = "Git Files" })     end, desc = "[G]it [f]iles" },
		{ SearchLeader .. "GS", function() Snacks.picker.git_stash({ title = "Git Stash" })     end, desc = "[G]it [S]tash" },
		{ SearchLeader .. "Gs", function() Snacks.picker.git_status({ title = "Git Status" })    end, desc = "[G]it [s]tatus" },
		{ SearchLeader .. "Gb", function() Snacks.picker.git_log_file({ title = "Git Buffer Commits" })  end, desc = "[G]it [b]uffer commits" },

		-- ── Diagnostics ───────────────────────────────────────────────────
		{ SearchLeader .. "dd", function() Snacks.picker.diagnostics_buffer({ title = "Diagnostics (Buffer)" }) end,                                          desc = "[d]iagnostics (buffer)" },
		{ SearchLeader .. "dp", function() Snacks.picker.diagnostics({ title = "Diagnostics (Project)" }) end,                                                 desc = "[d]iagnostics [p]roject" },
		-- ── Config navigation (SearchLeader+c = user config) ──────────────
		-- All SearchLeader+c* targets stdpath("config") so they always open the
		-- current user's own config files, regardless of NVIM_APPNAME.
		-- Personal/filetype-specific shortcuts belong in lua/plugins/.
		-- `p` reserved for project scope; use `L` for Lazy plugin list.
		{ SearchLeader .. "cL", function() Snacks.picker.lazy({ title = "Lazy Plugins" }) end,                                                             desc = "[L]azy plugins" },
		{ SearchLeader .. "cu", "<cmd>NoetherVim user<cr>", desc = "[u]ser settings" },
		{ SearchLeader .. "cc", function()
			Snacks.picker.files({ cwd = vim.fn.stdpath("config"), title = "Config Directory" })
		end, desc = "[c]onfig directory" },
		-- document / project navigation keymaps are personal -- add yours in lua/plugins/
	}) } },
	config = function(_, opts)
		name_close_key()
		-- Under yours, by snacks' own merge.
		opts.picker.layouts = require("snacks").config.merge(layouts_with_help_hint() or {}, opts.picker.layouts or {})
		-- `keep`, so a source this file configures above wins over the
		-- derived prompt rather than being overwritten by it.
		for name, derived in pairs(prompts_naming_confirm()) do
			opts.picker.sources[name] =
				vim.tbl_deep_extend("keep", opts.picker.sources[name] or {}, derived)
		end
		require("snacks").setup(opts)
		whole_rows()
		-- The dashboard unit (dashboard.lua) names this section; noethervim-tableaux
		-- looks it up by name too, so it stays registered here, once snacks is set up.
		-- Register a custom footer section that mirrors M.sections.startup but adds version.
		-- Must run after snacks is set up so require("snacks.dashboard") resolves.
		local dash = require("snacks.dashboard")

		dash.sections.noether_footer = function()
			-- Set the footer highlight at render time so it's guaranteed to
			-- exist before the extmark references it.
			vim.api.nvim_set_hl(0, "NoetherVimDashFooter", { link = "DiagnosticInfo" })
			local stats = (dash.lazy_stats and dash.lazy_stats.startuptime > 0 and dash.lazy_stats)
				or require("lazy").stats()
			local v = vim.version()
			local ms = math.floor(stats.startuptime * 100 + 0.5) / 100
			return {
				align = "center",
				text = {
					{
						string.format(" v%d.%d.%d   󰂖  %d/%d plugins   %sms",
							v.major, v.minor, v.patch,
							stats.loaded, stats.count, ms),
						hl = "NoetherVimDashFooter",
					},
				},
			}
		end
	end,
}
