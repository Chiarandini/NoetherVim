-- NoetherVim plugin: Treesitter
--  ╔══════════════════════════════════════════════════════════╗
--  ║                        Treesitter                        ║
--  ╚══════════════════════════════════════════════════════════╝
-- Syntax highlighting and treesitter text objects.
--
-- Override via: { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { ... } } }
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
return {

	-- treesitter itself
	{
		"nvim-treesitter/nvim-treesitter",
		lazy = false,
		branch = "main",

		dependencies = {
			"windwp/nvim-ts-autotag",
			{
				"nvim-treesitter/nvim-treesitter-textobjects",
				branch = "main",
			},
		},
		build = ":TSUpdate",
		opts_extend = { "ensure_installed", "highlight.disable", "textobjects.select.disable" },

		opts = {
			ensure_installed = { "lua", "vim", "vimdoc", "query", "markdown", "markdown_inline" },
			auto_install = true,
			highlight = {
				enable = true,
				-- Parser names. VimTeX's math detection reads the regex
				-- syntax, which treesitter highlighting switches off.
				disable = { "latex", "bibtex" },
			},
			textobjects = {
				-- Every key below is mapped only in buffers whose language
				-- defines its capture, so a key never sits dead on top of
				-- mini.ai, snacks or a Vim built-in that would have worked:
				-- `]i` and `>I` exist in tex buffers alone, where
				-- NoetherVim-tex's query defines `@item.outer`.
				select = {
					enable = true,
					-- Parser names. In tex and bib buffers VimTeX's own text
					-- objects (`ac` / `ic` a command, `ae` an environment, ...)
					-- are the ones wanted.
					disable = { "latex", "bibtex" },
					lookahead = true,
					keymaps = {
						["af"] = { query = "@function.outer", desc = "a function" },
						["if"] = { query = "@function.inner", desc = "inner function" },
						["aC"] = { query = "@class.outer", desc = "a class" },
						["iC"] = { query = "@class.inner", desc = "inner class" },
						["av"] = { query = "@parameter.outer", desc = "a parameter" },
						["iv"] = { query = "@parameter.inner", desc = "inner parameter" },
						-- Loop sits on aL/iL, not al/il: `il` is the inner-line
						-- text object from keymaps.lua, which is language-agnostic
						-- and used far more often than a loop body.
						["aL"] = { query = "@loop.outer", desc = "a loop" },
						["iL"] = { query = "@loop.inner", desc = "inner loop" },
						["ai"] = { query = "@conditional.outer", desc = "a conditional" },
						["ii"] = { query = "@conditional.inner", desc = "inner conditional" },
						["ar"] = { query = "@return.outer", desc = "a return" },
						["ir"] = { query = "@return.inner", desc = "inner return" },
						["ac"] = { query = "@comment.outer", desc = "a comment" },
						["ic"] = { query = "@comment.inner", desc = "inner comment" },
						["aM"] = { query = "@markdown_metadata.outer", desc = "front matter" },
					},
					selection_modes = {
						["@parameter.outer"] = "v",
						["@function.outer"] = "V",
						["@class.outer"] = "V",
						["@markdown_metadata.outer"] = "V",
					},
					-- Off: the plugin extends a selection over whitespace up to
					-- the next non-blank character, across the line break. That
					-- made `dac` on a trailing comment join the next line onto
					-- it, `cir` eat the space after `return`, and `daf` (being
					-- linewise) take the whole line after the function.
					include_surrounding_whitespace = false,
				},
				swap = {
					enable = true,
					-- `>A` / `<A`, not `>>` / `<<`: those stay Vim's indent. A
					-- capital after `>` is no motion, so these shadow nothing,
					-- where `>i` used to swallow `>ip` and `>iw`.
					swap_next = {
						[">A"] = { query = "@parameter.inner", desc = "swap argument with next" },
						[">I"] = { query = "@item.outer", desc = "swap item with next" },
					},
					swap_previous = {
						["<A"] = { query = "@parameter.inner", desc = "swap argument with previous" },
						["<I"] = { query = "@item.outer", desc = "swap item with previous" },
					},
				},
				move = {
					enable = true,
					set_jumps = true,
					goto_next_start = {
						["]i"] = { query = "@item.outer", desc = "next item" },
						-- LaTeX env navigation (]g/[g, ]p/[p, ]x/[x, ]P/[P, ]X/[X)
						-- lives in noethervim-tex: lua/noethervim-tex/treesitter_textobjects.lua
					},
					goto_previous_start = {
						["[i"] = { query = "@item.outer", desc = "previous item" },
					},
				},
				-- No `lsp_interop` block: `main` dropped that module, so the
				-- gPf / gPC peek-definition maps it used to provide have no
				-- implementation left to point at.
			},
		},
		config = function(_, opts)
			local ok_autotag, autotag = pcall(require, "nvim-ts-autotag")
			if ok_autotag then autotag.setup({}) end

			-- ── What `main` no longer does for us ─────────────────────────
			-- Everything from here down applies `opts` by hand. On `master`
			-- a single configs.setup(opts) call did all of it.

			-- The text objects plugin can be switched off on its own
			-- (`enabled = false`); highlighting and parsers carry on.
			local ok_to, textobjects_plugin = pcall(require, "nvim-treesitter-textobjects")
			local textobjects = ok_to and opts.textobjects or {}
			if ok_to then
				-- The plugin reads these from its own config module.
				local select, move = textobjects.select or {}, textobjects.move or {}
				textobjects_plugin.setup({
					select = {
						lookahead                      = select.lookahead,
						lookbehind                     = select.lookbehind,
						selection_modes                = select.selection_modes,
						include_surrounding_whitespace = select.include_surrounding_whitespace,
					},
					move = { set_jumps = move.set_jumps },
				})
			end

			--- `lang` from a list of parser names, as a set. A filetype is
			--- accepted too: they differ (a `tex` buffer is parsed by
			--- `latex`), and matching only one let `{ "latex" }` block nothing.
			local function set_of(list)
				local set = {}
				for _, name in ipairs(list or {}) do set[name] = true end
				return set
			end
			local select_off = set_of(textobjects.select and textobjects.select.disable)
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

			--- A keymap value is a capture table, a bare capture string, or
			--- `false` to drop a key NoetherVim maps. A table's `query` may be
			--- a list of captures, as the plugin accepts.
			local function capture(value)
				if type(value) == "table" then
					return value.query, value.query_group or "textobjects", value.desc
				elseif type(value) == "string" then
					return value, "textobjects", nil
				end
			end

			--- The captures `lang` defines in a query group, as "@name" keys.
			--- vim.treesitter.query.get is cached, and the cache is reset when
			--- the runtimepath changes, so a query extended by a plugin that
			--- loads later (NoetherVim-tex's `@item.outer`) is seen then.
			local function captures(lang, group)
				local ok, query = pcall(vim.treesitter.query.get, lang, group)
				local found = {}
				for _, name in ipairs(ok and query and query.captures or {}) do
					found["@" .. name] = true
				end
				return found
			end

			--- True when something already mapped `lhs` in this buffer.
			local function taken(bufnr, mode, lhs)
				local raw = vim.keycode(lhs)
				for _, m in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
					if m.lhsraw == raw or m.lhsrawalt == raw then return true end
				end
				return false
			end

			-- Undone when the filetype changes, before the new filetype's
			-- plugins load: VimTeX declines to map a key that is taken, so
			-- `:set ft=tex` on a markdown buffer used to leave `ac` / `ic`
			-- dead. The highlighter goes too, or a python buffer set to tex
			-- kept python colours. No single quotes: the code sits inside one.
			local undo = "exe 'lua"
				.. " for _, k in ipairs(vim.b.noethervim_textobjects or {}) do"
				.. " pcall(vim.keymap.del, k[1], k[2], { buf = 0 }) end"
				.. " if vim.b.noethervim_ts_highlight then pcall(vim.treesitter.stop, 0) end"
				.. " vim.b.noethervim_textobjects = nil vim.b.noethervim_ts_highlight = nil'"

			local function arm_undo(bufnr)
				require("noethervim.util").undo_ftplugin(bufnr, undo)
			end

			--- Text objects, motions and swaps for one buffer. Per buffer, and
			--- only where the language defines the capture. A key that
			--- something else already mapped in the buffer stays theirs: a
			--- filetype plugin knows its language better than a generic
			--- capture does.
			local function install_textobjects(bufnr, lang)
				if not ok_to then return end
				local ft = vim.bo[bufnr].filetype
				local found = {}
				local installed = {}
				--- `expr`: `method` returns the keys to run (the swaps' `g@l`).
				local function map(modes, lhs, value, method, expr)
					local query, group, desc = capture(value)
					if not query then return end
					found[group] = found[group] or captures(lang, group)
					local any = false
					for _, q in ipairs(type(query) == "table" and query or { query }) do
						any = any or found[group][q] == true
					end
					if not any then return end
					for _, mode in ipairs(modes) do
						if not taken(bufnr, mode, lhs) then
							vim.keymap.set(mode, lhs, function() return method(query, group) end,
								{ buf = bufnr, expr = expr, desc = desc or table.concat(type(query) == "table" and query or { query }, " ") })
							installed[#installed + 1] = { mode, lhs }
						end
					end
				end

				local select = textobjects.select
				if select and select.enable and not (select_off[ft] or select_off[lang]) then
					local fn = require("nvim-treesitter-textobjects.select").select_textobject
					for lhs, value in pairs(select.keymaps or {}) do
						map({ "x", "o" }, lhs, value, fn)
					end
				end

				local move = textobjects.move
				if move and move.enable then
					local fns = require("nvim-treesitter-textobjects.move")
					for _, direction in ipairs({
						"goto_next_start", "goto_next_end",
						"goto_previous_start", "goto_previous_end",
					}) do
						for lhs, value in pairs(move[direction] or {}) do
							map({ "n", "x", "o" }, lhs, value, fns[direction])
						end
					end
				end

				-- Not the plugin's own swap: that one takes the next capture
				-- anywhere later in the buffer, past the end of the list.
				local swap = textobjects.swap
				if swap and swap.enable then
					local fns = require("noethervim.lib.treesitter.swap")
					for direction, fn in pairs({ swap_next = fns.next, swap_previous = fns.previous }) do
						for lhs, value in pairs(swap[direction] or {}) do
							map({ "n" }, lhs, value, fn, true)
						end
					end
				end

				if #installed == 0 then return end
				-- Added to, not replaced: a parser installed mid-session runs
				-- this again for the buffer.
				local all = vim.b[bufnr].noethervim_textobjects or {}
				vim.list_extend(all, installed)
				vim.b[bufnr].noethervim_textobjects = all
				arm_undo(bufnr)
			end

			--- Start the highlighter, honouring `highlight.disable`. A
			--- disabled language is stopped as well, since Neovim's own
			--- lua, markdown, help and query ftplugins start it themselves.
			local function highlight_buffer(bufnr, lang)
				local ft = vim.bo[bufnr].filetype
				if not highlight.enable or highlight_disabled(lang, ft, bufnr) then
					pcall(vim.treesitter.stop, bufnr)
				elseif pcall(vim.treesitter.start, bufnr, lang) then
					vim.b[bufnr].noethervim_ts_highlight = lang
					arm_undo(bufnr)
				end
			end

			local function setup_buffer(bufnr)
				if not vim.api.nvim_buf_is_valid(bufnr) then return end
				local ft = vim.bo[bufnr].filetype
				if ft == "" then return end
				local lang = vim.treesitter.language.get_lang(ft) or ft
				highlight_buffer(bufnr, lang)
				install_textobjects(bufnr, lang)
			end

			vim.api.nvim_create_autocmd("FileType", {
				group = vim.api.nvim_create_augroup("noethervim_treesitter", { clear = true }),
				callback = function(args) setup_buffer(args.buf) end,
			})

			-- A buffer already loaded when this runs (a config reload) missed
			-- its FileType.
			for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
				if vim.api.nvim_buf_is_loaded(bufnr) then
					setup_buffer(bufnr)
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
					.. "Install it (e.g. `brew install tree-sitter`) then restart Neovim.",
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
										setup_buffer(bufnr)
									end
								end
							end)
						end)
					end,
				})
			end
		end,
	},
}
