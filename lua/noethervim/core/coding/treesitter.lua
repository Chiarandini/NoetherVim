-- NoetherVim plugin: Treesitter
--  ╔══════════════════════════════════════════════════════════╗
--  ║                        Treesitter                        ║
--  ╚══════════════════════════════════════════════════════════╝
-- Syntax highlighting, parsers, and treesitter text objects.
--
-- Override via: { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { ... } } }
-- Text object options (lookahead, selection_modes) are textobjects-extras'
-- own `opts`; the keys are rows, below.
--
-- ON THE `main` BRANCH
-- nvim-treesitter's `main` branch removed the `nvim-treesitter.configs`
-- module that used to read the whole table below and install everything in
-- it. The `opts` shape here is unchanged anyway, because it is the shape
-- users write overrides against; what changed is that `config` now applies
-- it by hand. Anything declared in `opts` and not applied below is dead, so
-- add the wiring at the same time as the option.
--
-- `branch` is pinned rather than left to the repository default. It is not
-- cosmetic: the two branches take different config, and a spec that silently
-- follows whichever branch upstream defaults to would change API underneath
-- this file.
--
-- Not lazy-loaded. Upstream does not support it on `main`, and loading on
-- BufReadPost left a file that did not exist yet (`nvim new.py`) with no
-- highlighting and no text objects at all.

local rows = require("noethervim.keymaps.rows")

-- Selecting and swapping are textobjects-extras' (|textobjects-extras|):
-- an object later on the cursor's line but never a later line, counts, the
-- language under the cursor (the code in a markdown fence), and a failed
-- object that cancels the operator. Moving is nvim-treesitter-textobjects'.
local function select_object(capture)
	require("textobjects_extras").select(capture)
end
local function swap_with(direction, capture)
	local te = require("textobjects_extras")
	return direction == "next" and te.swap_next(capture) or te.swap_previous(capture)
end
local function move_to(direction, capture)
	require("nvim-treesitter-textobjects.move")[direction](capture, "textobjects")
end

-- Text objects, swaps and motions. `ts` rows: each is mapped, buffer-local,
-- only where the buffer's language, or one injected into it, defines its
-- capture, so a key never sits dead on top of mini.ai, snacks or a Vim
-- built-in that would have worked. In tex buffers VimTeX's own objects
-- (`ac` / `ic` a command) keep their keys, as any mapping a filetype plugin
-- makes in the buffer does, and `]i` / `>I` exist there alone:
-- NoetherVim-tex's query defines `@item.outer`.
local O, NXO = { "x", "o" }, { "n", "x", "o" }
local SET = "textobjects"
local OBJECT_ROWS = {
	{ "af", function() select_object("@function.outer") end, mode = O, ts = "@function.outer", desc = "a function" },
	{ "if", function() select_object("@function.inner") end, mode = O, ts = "@function.inner", desc = "inner function" },
	{ "aC", function() select_object("@class.outer") end, mode = O, ts = "@class.outer", desc = "a class" },
	{ "iC", function() select_object("@class.inner") end, mode = O, ts = "@class.inner", desc = "inner class" },
	{ "av", function() select_object("@parameter.outer") end, mode = O, ts = "@parameter.outer", desc = "a parameter" },
	{ "iv", function() select_object("@parameter.inner") end, mode = O, ts = "@parameter.inner", desc = "inner parameter" },
	-- Loop sits on aL/iL, not al/il: `il` is the inner-line text object from
	-- keymaps.lua, which is language-agnostic and used far more often.
	{ "aL", function() select_object("@loop.outer") end, mode = O, ts = "@loop.outer", desc = "a loop" },
	{ "iL", function() select_object("@loop.inner") end, mode = O, ts = "@loop.inner", desc = "inner loop" },
	{ "ai", function() select_object("@conditional.outer") end, mode = O, ts = "@conditional.outer", desc = "a conditional" },
	{ "ii", function() select_object("@conditional.inner") end, mode = O, ts = "@conditional.inner", desc = "inner conditional" },
	{ "ar", function() select_object("@return.outer") end, mode = O, ts = "@return.outer", desc = "a return" },
	{ "ir", function() select_object("@return.inner") end, mode = O, ts = "@return.inner", desc = "inner return" },
	{ "ac", function() select_object("@comment.outer") end, mode = O, ts = "@comment.outer", desc = "a comment" },
	{ "ic", function() select_object("@comment.inner") end, mode = O, ts = "@comment.inner", desc = "inner comment" },
	{ "aM", function() select_object("@markdown_metadata.outer") end, mode = O, ts = "@markdown_metadata.outer", desc = "front matter" },

	-- `>A` / `<A`, not `>>` / `<<`: those stay Vim's indent. A capital after
	-- `>` is no motion, so these shadow nothing, where `>i` used to swallow
	-- `>ip` and `>iw`. `expr`: the swap runs as the `g@l` it returns.
	{ ">A", function() return swap_with("next", "@parameter.inner") end, expr = true, ts = "@parameter.inner", desc = "swap argument with next" },
	{ "<A", function() return swap_with("previous", "@parameter.inner") end, expr = true, ts = "@parameter.inner", desc = "swap argument with previous" },
	{ ">I", function() return swap_with("next", "@item.outer") end, expr = true, ts = "@item.outer", desc = "swap item with next" },
	{ "<I", function() return swap_with("previous", "@item.outer") end, expr = true, ts = "@item.outer", desc = "swap item with previous" },
}

local MOVE_ROWS = {
	-- Vim's own `]i` / `[i` show a line with the keyword, so these are
	-- `remaps` as well. LaTeX environment motions (]g, ]p, ]x, ...) live in
	-- NoetherVim-tex: lua/noethervim-tex/treesitter_textobjects.lua.
	{ "]i", function() move_to("goto_next_start", "@item.outer") end, mode = NXO, ts = "@item.outer", set = { SET, "remaps" }, desc = "next item" },
	{ "[i", function() move_to("goto_previous_start", "@item.outer") end, mode = NXO, ts = "@item.outer", set = { SET, "remaps" }, desc = "previous item" },
}
for _, list in ipairs({ OBJECT_ROWS, MOVE_ROWS }) do
	for _, row in ipairs(list) do row.set = row.set or SET end
end

return {

	-- treesitter itself: highlighting and parsers
	{
		"nvim-treesitter/nvim-treesitter",
		lazy = false,
		branch = "main",

		dependencies = {
			"windwp/nvim-ts-autotag",
			-- Loaded at startup with this spec: its queries are what the `ts`
			-- rows check at a buffer's FileType, so a lazy-loaded one would
			-- leave the first buffer without its text objects.
			"nvim-treesitter/nvim-treesitter-textobjects",
		},
		build = ":TSUpdate",
		opts_extend = { "ensure_installed", "highlight.disable" },

		opts = {
			ensure_installed = { "lua", "vim", "vimdoc", "query", "markdown", "markdown_inline" },
			auto_install = true,
			highlight = {
				enable = true,
				-- Parser names. VimTeX's math detection reads the regex
				-- syntax, which treesitter highlighting switches off.
				disable = { "latex", "bibtex" },
			},
		},
		config = function(_, opts)
			-- This spec's `opts.textobjects` was the text object table until
			-- the text objects became rows. An override written against it
			-- would otherwise be ignored without a word.
			if opts.textobjects ~= nil then
				vim.notify("NoetherVim: nvim-treesitter's `opts.textobjects` is no longer read: the text objects are NoetherVim keys. "
					.. "Drop one with `keys = { { \"ac\", false } }` on textobjects-extras.nvim, "
					.. "or all of them with `keymaps = { textobjects = false }` in lua/config.lua; "
					.. "lookahead and selection_modes are textobjects-extras' own `opts`. "
					.. "See :help noethervim-textobjects", vim.log.levels.WARN)
			end

			-- ── What `main` no longer does for us ─────────────────────────
			-- Everything from here down applies `opts` by hand. On `master`
			-- a single configs.setup(opts) call did all of it.

			--- `list` as a set. Names a parser or a filetype: they differ (a
			--- `tex` buffer is parsed by `latex`), and matching only one let
			--- `{ "latex" }` block nothing.
			local function set_of(list)
				local set = {}
				for _, name in ipairs(list or {}) do set[name] = true end
				return set
			end
			local highlight = opts.highlight or {}
			-- A list of names, or master's `function(lang, buf)`.
			local highlight_off = type(highlight.disable) == "function" and {} or set_of(highlight.disable)
			local function highlight_disabled(lang, ft, bufnr)
				if type(highlight.disable) == "function" then
					local ok, off = pcall(highlight.disable, lang, bufnr)
					return ok and off == true
				end
				return highlight_off[lang] or highlight_off[ft] or false
			end

			-- Undone when the filetype changes, before the new filetype's
			-- plugins load, or a python buffer set to tex kept python
			-- colours. No single quotes: the code sits inside one.
			local undo = "exe 'lua if vim.b.noethervim_ts_highlight then pcall(vim.treesitter.stop, 0) end"
				.. " vim.b.noethervim_ts_highlight = nil'"

			--- Start the highlighter, honouring `highlight.disable`. A
			--- disabled language is stopped as well, since Neovim's own
			--- lua, markdown, help and query ftplugins start it themselves.
			local function highlight_buffer(bufnr)
				if not vim.api.nvim_buf_is_valid(bufnr) then return end
				local ft = vim.bo[bufnr].filetype
				if ft == "" then return end
				local lang = vim.treesitter.language.get_lang(ft) or ft
				if not highlight.enable or highlight_disabled(lang, ft, bufnr) then
					pcall(vim.treesitter.stop, bufnr)
				elseif pcall(vim.treesitter.start, bufnr, lang) then
					vim.b[bufnr].noethervim_ts_highlight = lang
					require("noethervim.util").undo_ftplugin(bufnr, undo)
				end
			end

			vim.api.nvim_create_autocmd("FileType", {
				group = vim.api.nvim_create_augroup("noethervim_treesitter", { clear = true }),
				callback = function(args) highlight_buffer(args.buf) end,
			})

			-- A buffer already loaded when this runs (a config reload) missed
			-- its FileType.
			for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
				if vim.api.nvim_buf_is_loaded(bufnr) then
					highlight_buffer(bufnr)
				end
			end

			-- ensure_installed / auto_install: nvim-treesitter's new API no
			-- longer processes these via setup(), so we handle them directly,
			-- unless vim.g.noethervim_auto_install = false declines every fetch
			-- (health then lists the parsers missing). All parsers require the
			-- tree-sitter CLI (nvim-treesitter now uses `tree-sitter build`);
			-- warn once if missing.
			local fetch = vim.g.noethervim_auto_install ~= false
			local has_ts_cli = vim.fn.executable("tree-sitter") == 1
			if not fetch then return end

			if not has_ts_cli then
				vim.notify(
					"tree-sitter CLI not found: parsers cannot be installed.\n"
					.. "Install tree-sitter-cli 0.26.1 or newer (macOS: `brew install tree-sitter-cli`;\n"
					.. "Linux: see Requirements in NoetherVim's README), then restart Neovim.",
					vim.log.levels.WARN
				)
				return
			end

			local ts = require("nvim-treesitter")
			if opts.ensure_installed then
				local installed = ts.get_installed()
				local to_install = vim.tbl_filter(function(lang)
					return not vim.tbl_contains(installed, lang)
				end, opts.ensure_installed)
				if #to_install > 0 then
					ts.install(to_install, { summary = true })
				end
			end

			-- The queries change with the plugin, the parsers only when its
			-- `build` has compiled them, in the background: quitting before
			-- that leaves parsers the queries do not fit, and an error in
			-- every buffer with that language in it. Does nothing when each
			-- parser is the one the plugin names.
			vim.api.nvim_create_autocmd("User", {
				pattern = "VeryLazy",
				once = true,
				callback = function() ts.update() end,
			})

			if opts.auto_install then
				local registry = require("nvim-treesitter.parsers")
				vim.api.nvim_create_autocmd("FileType", {
					group = vim.api.nvim_create_augroup("noethervim_ts_auto_install", { clear = true }),
					callback = function(args)
						local lang = vim.treesitter.language.get_lang(args.match)
						if not lang then return end
						-- Skip if the parser is already installed or doesn't exist
						-- in nvim-treesitter's registry (plugin-internal filetypes).
						if pcall(vim.treesitter.language.inspect, lang) then return end
						if not registry[lang] then return end
						-- Once it is in, give the buffers waiting on it what their
						-- FileType could not: highlighting and text objects.
						ts.install(lang, { summary = true }):await(function(err)
							if err then return end
							vim.schedule(function()
								for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
									if vim.api.nvim_buf_is_loaded(bufnr)
										and vim.treesitter.language.get_lang(vim.bo[bufnr].filetype) == lang then
										highlight_buffer(bufnr)
										rows.remap(bufnr)
									end
								end
							end)
						end)
					end,
				})
			end
		end,
	},

	-- The `textobjects` queries every text object reads, and the motions
	-- `]i` / `[i` (MOVE_ROWS above).
	{
		"nvim-treesitter/nvim-treesitter-textobjects",
		branch = "main",
		opts = { move = { set_jumps = true } },
		specs = { { "NoetherVim", optional = true, opts = rows.contribute("nvim-treesitter-textobjects", MOVE_ROWS) } },
	},

	-- Selecting and swapping text objects. Its options are its own `opts`;
	-- its keys are NoetherVim rows (OBJECT_ROWS above). Turn one off with
	-- `keys = { { "af", false } }` on this spec, or all of them with
	-- `keymaps = { textobjects = false }` in lua/config.lua.
	{
		"Chiarandini/textobjects-extras.nvim",
		lazy = true,
		main = "textobjects_extras",
		opts = {
			selection_modes = {
				["@function.outer"] = "V",
				["@class.outer"] = "V",
				["@markdown_metadata.outer"] = "V",
			},
		},
		specs = { { "NoetherVim", optional = true, opts = rows.contribute("textobjects-extras.nvim", OBJECT_ROWS) } },
	},

	-- Auto-close and rename HTML / JSX tags, from the treesitter tree.
	{
		"windwp/nvim-ts-autotag",
		opts = {},
	},
}
