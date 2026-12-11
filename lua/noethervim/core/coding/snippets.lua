-- NoetherVim plugin: LuaSnip Snippet Engine
-- Snippet files live in <config>/LuaSnip/<ft>.lua or LuaSnip/<ft>/*.lua; edit with
-- SearchLeader+es or :LuaSnipEdit. Snippet files: noethervim.snippets.files.
-- Tab/S-Tab jumping is handled by blink.cmp; <C-q> cycles choice nodes.
local SearchLeader = require("noethervim.util").search_leader

--- Tear every snippet out of the current buffer.
---
--- Unlinking alone is not enough. `unlink_current()` drops one snippet
--- and hands the cursor to its neighbour, but it leaves LuaSnip's
--- extmarks behind -- a buffer that has been unlinked down to no active
--- node still carries marks that keep highlighting text and can confuse
--- later expansions. Those are the leftovers that need clearing, and
--- they survive even when there is no current node to unlink at all.
local function stop_all_snippets()
	local ls = require('luasnip')
	local session = require('luasnip.session')
	local buf = vim.api.nvim_get_current_buf()

	-- Bounded: this is interactive, and a jumplist that somehow never
	-- clears would otherwise hang the editor rather than misbehave.
	local unlinked = 0
	while session.current_nodes[buf] and unlinked < 100 do
		ls.unlink_current()
		unlinked = unlinked + 1
	end
	session.current_nodes[buf] = nil

	local stale = #vim.api.nvim_buf_get_extmarks(buf, session.ns_id, 0, -1, {})
	vim.api.nvim_buf_clear_namespace(buf, session.ns_id, 0, -1)
	return unlinked, stale
end

local function stop_all_and_report()
	local unlinked, stale = stop_all_snippets()
	if unlinked == 0 and stale == 0 then
		vim.notify("no snippets to stop", vim.log.levels.WARN)
	else
		vim.notify(
			string.format("stopped %d snippet(s), cleared %d mark(s)", unlinked, stale),
			vim.log.levels.INFO)
	end
end

--- Whether this buffer has anything for a stop to act on: a live snippet,
--- or the extmarks one leaves behind after being unlinked.
local function has_snippet_state()
	local buf = vim.api.nvim_get_current_buf()
	local session = require('luasnip.session')
	if session.current_nodes[buf] then return true end
	return #vim.api.nvim_buf_get_extmarks(buf, session.ns_id, 0, -1, {}) > 0
end

return {
{
	"L3MON4D3/LuaSnip",
	-- 2.x, not 1.x. The 1.x loader registers a collection twice when a
	-- `lazy_load` runs re-entrantly, which happens whenever a snippet file
	-- requires a module from a plugin that is itself loaded on demand: the
	-- outer load is still iterating the collection list when the inner one
	-- appends to it. Every affected trigger then expands from two snippets
	-- and appears twice in the completion menu. The loaders were rewritten
	-- upstream and 2.x does not do it.
	version = "2.*",
	build = "make install_jsregexp",
	event = "InsertEnter",
	cmd = { "LuaSnipEdit", "LuaSnipStop" },
	specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("LuaSnip", {
		{ SearchLeader .. "es", "<cmd>LuaSnipEdit<cr>", desc = "edit snippets" },
		-- Tab/S-Tab snippet navigation is handled by blink.cmp (snippets.preset = "luasnip").
		-- <c-q> cycles a choice node (not in blink's domain), and is itself elsewhere.
		{ "<c-q>", function()
				return require("luasnip").choice_active() and "<Plug>luasnip-next-choice" or "<c-q>"
			end, mode = { "i", "s" }, expr = true, silent = true, remap = true, desc = "next choice" },
		-- jk expand/jump: personal preference -- add to lua/user/ if desired.
		{ "<leader>u", function() require("luasnip").unlink_current() end, desc = "unlink current snippet" },
		-- Put the cursor back inside a snippet you have already walked out of,
		-- so a tabstop you filled in wrongly can be filled in again without
		-- retyping the snippet. LuaSnip finds the node by position, so the
		-- cursor only has to be somewhere in the snippet's text. Raises when
		-- there is nothing there, which is a routine miss, so it is reported
		-- plainly.
		{ "<leader>j", function()
			if not pcall(require("luasnip").activate_node) then
				vim.notify("no snippet under the cursor", vim.log.levels.WARN)
			end
		end, desc = "jump back into the snippet under the cursor" },
		-- Insert-mode <C-u> is Vim's "delete what you have typed on this line",
		-- which is worth more than an unconditional snippet escape hatch: a
		-- snippet is active for a few seconds an hour, and that key is reached
		-- for constantly. So stop snippets only when there are snippets to stop,
		-- and otherwise pass the keystroke through untouched, the way <C-q>
		-- above leaves <C-q> alone unless a choice node is active.
		--
		-- Select mode has no comparable native <C-u>, and reaching it at all
		-- almost always means sitting on a tabstop, so there it always stops.
		{ "<c-u>", function()
			if has_snippet_state() then
				stop_all_and_report()
			else
				-- Neovim's own <C-u>, undo point included. 'i': ahead of
				-- anything already in the typeahead, so the replayed key lands
				-- where it was pressed. 'n' so it is not fed back through this
				-- mapping.
				vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-g>u<C-u>", true, false, true), "ni", false)
			end
		end, mode = "i", desc = "stop all snippets, else delete entered text" },
		{ "<c-u>", stop_all_and_report, mode = "s", desc = "stop all snippets" },
		-- <Leader>, not <LocalLeader>: stopping snippets is a global action that
		-- happens to act on this buffer. Capital for the stronger of the pair,
		-- next to <Leader>u, which unlinks only the snippet you are in.
		{ "<leader>U", stop_all_and_report, desc = "stop all snippets" },
	}, {
		-- From startup, not when LuaSnip loads on InsertEnter: a snippet file
		-- opened with :e before then still opens by who owns it, with its keys.
		startup = { ["snippets.files"] = function() require("noethervim.snippets.files").setup() end },
	}) },
		-- LuaSnip is blink.cmp's snippet engine. Without LuaSnip, blink falls
		-- back to its own engine and none of this applies.
		{ "saghen/blink.cmp", optional = true,
			dependencies = { "L3MON4D3/LuaSnip" },
			opts = {
				snippets = {
					preset = "luasnip",
					-- Override active/jump so that Tab expands snippets even when
					-- the completion menu is visible (e.g. vimtex's ':' trigger
					-- shows the menu while LuaSnip has an expandable snippet).
					-- The default luasnip preset gates expansion on the menu being
					-- hidden (is_hidden_snippet), which blocks expansion in tex.
					active = function(filter)
						local ls = require("luasnip")
						if filter and filter.direction then
							if filter.direction == 1 then return ls.expand_or_locally_jumpable() end
							return ls.locally_jumpable(filter.direction)
						end
						return ls.expand_or_locally_jumpable()
					end,
					jump = function(direction)
						local ls = require("luasnip")
						if direction == 1 then return ls.expand_or_jump() end
						return ls.locally_jumpable(direction) and ls.jump(direction)
					end,
				},
				sources = { providers = {
					snippets = {
						max_items = 8, -- large LuaSnip set; cap what reaches the renderer
						-- Hide snippets whose trigger is a pattern rather than
						-- literal text. blink's adapter sets `insertText =
						-- snip.trigger` on every item, so accepting one of these
						-- pastes the pattern itself: `:defn` would yield
						-- `:defn%s?([:%w-...])` in the buffer. They stay
						-- expandable: typing the trigger and pressing Tab routes
						-- through snippet_forward -> luasnip's expand_or_jump.
						-- What counts as a pattern takes two tests, and the reasoning
						-- lives with the predicate, which the snippet picker shares for
						-- labelling: a pattern names nothing a reader recognises.
						transform_items = function(_, items)
							local ok, ls = pcall(require, "luasnip")
							if not ok then return items end
							local snippets = require("noethervim.snippets.engine")
							return vim.tbl_filter(function(item)
								local id = item.data and item.data.snip_id
								if not id then return true end
								local snip = ls.get_id_snippet(id)
								if not snip then return true end
								return not snippets.is_pattern_trigger(snip)
							end, items)
						end,
					},
				} },
			},
		},
	},

config = function(_, opts)
	local ls = require('luasnip')
	local types = require("luasnip.util.types")

	local defaults = {
		-- The four settings that decide how snippets in a buffer connect to
		-- each other. Only the first departs from the stock behavior.
		--
		-- keep_roots: remember every snippet expanded in the buffer, not just
		-- the newest. It changes no jump anywhere; what it buys is <Leader>j,
		-- which cannot reach a snippet the buffer has forgotten.
		--
		-- The other three stay off, because each of them puts jumps on keys
		-- that blink.cmp already owns. link_roots lets <S-Tab> walk backwards
		-- out of the snippet you are in and into an unrelated earlier one.
		-- exit_roots = false leaves a finished snippet active at its last
		-- node, so <S-Tab> re-enters something you thought you were done
		-- with. link_children governs jumping from a node into a snippet
		-- nested inside it; it is left alone because <Leader>j reaches a
		-- nested snippet by position anyway.
		keep_roots = true,
		link_roots = false,
		exit_roots = true,
		link_children = false,
		update_events = "TextChanged,TextChangedI",
		enable_autosnippets = true,
		-- Record the file each snippet came from. It costs a small table per
		-- snippet and buys the only durable way to name one: a trigger is not
		-- unique (`iff` is deliberately two snippets, one for text and one for
		-- maths), so anything that reports or acts on a single snippet needs
		-- its origin. :checkhealth uses it to say which files a repeated
		-- trigger comes from.
		loaders_store_source = true,
		ext_opts = {
			[types.choiceNode] = {
				active = {
					virt_text = { { " « (cycle: <C-q>, fuzzy: <c-s-q>)", "GruvboxGreenBold" } },
				},
			},
			[types.insertNode] = {
				active = {
					virt_text = { { "●", "NonText" } },
				},
				unvisited = {
					virt_text = { { "..", "GruvboxBlue" } },
				},
			},
		},
		ft_func = function()
			-- trimempty: an unset 'filetype' splits to { "" }, which shows up as a
			-- blank row in the :LuaSnipEdit filetype prompt and names nothing.
			return vim.split(vim.bo.filetype, ".", { plain = true, trimempty = true })
		end,
		load_ft_func = require("luasnip.extras.filetype_functions").extend_load_ft({
			html = { 'javascript' },
			lua  = { 'vim' },
		}),
		cut_selection_keys = "<Tab>",
	}
	ls.setup(vim.tbl_deep_extend("force", defaults, opts))

	-- lazy_paths, not paths: a root that does not exist is dropped at startup
	-- with nothing but a line in the log, and a fresh install has no
	-- <config>/LuaSnip yet, so the first snippet file written there would stay
	-- unregistered until the next restart. lazy_paths watches for the
	-- directory's creation instead. Empty `paths` is what keeps the runtimepath
	-- scan for `luasnippets/` directories switched off; plugins that ship
	-- snippets register their own collections and are already accounted for.
	-- libuv watchers alongside the default BufWritePost ones, so a snippet
	-- edited in one Neovim reaches every other instance running at the time.
	-- Ahead of the loader, not after it: LuaSnip is loaded on InsertEnter, so
	-- the buffer already has a filetype and lazy_load can register its
	-- snippets during this call. Installed afterwards, the listener would miss
	-- that first batch and snippets you had switched off would come back until
	-- the next load.
	require("noethervim.snippets.store").install()

	-- Your snippets, unless the user layer is off.
	local user_dir = require("noethervim.config").user_dir()
	require("luasnip.loaders.from_lua").lazy_load({
		paths = {},
		lazy_paths = user_dir and { user_dir .. "/LuaSnip" } or {},
		fs_event_providers = { autocmd = true, libuv = true },
	})

	-- :LuaSnipEdit lists the snippet files for this buffer's filetypes, yours
	-- first, and offers a new one where you have none. How each opens is the
	-- rule every snippet file opens by: yours editable, a plugin's installed
	-- copy read-only (noethervim.snippets.files).
	local default = require('noethervim.default')
	default.command('LuaSnipEdit', function() require('noethervim.snippets.files').edit() end,
		{ desc = "edit snippet files (yours first; a plugin's read-only)" })
	default.command('LuaSnipStop', stop_all_and_report,
		{ desc = 'Stop every snippet in the buffer and clear leftover marks' })

end
}

}
