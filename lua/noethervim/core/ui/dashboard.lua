-- NoetherVim plugin: dashboard (snacks)

-- Dashboard wordmark. The distribution shipped snacks' NEOVIM art with a
-- dash bolted on either side, so the first thing a new user saw branded
-- their install as plain Neovim -- with no evidence they had installed a
-- distribution at all.
--
-- NOETHER is noethervim-tableaux's; VIM is the tail of snacks' own art, so
-- the letterforms match by construction rather than by redrawing them.
--
-- 83 columns, which is wider than most defaults: `header` picks the narrow
-- wordmark below when the window cannot hold it, since a clipped logo reads
-- worse than a plain one.
local _wordmark = table.concat({
	"███╗   ██╗ ██████╗ ███████╗████████╗██╗  ██╗███████╗██████╗ ██╗   ██╗██╗███╗   ███╗",
	"████╗  ██║██╔═══██╗██╔════╝╚══██╔══╝██║  ██║██╔════╝██╔══██╗██║   ██║██║████╗ ████║",
	"██╔██╗ ██║██║   ██║█████╗     ██║   ███████║█████╗  ██████╔╝██║   ██║██║██╔████╔██║",
	"██║╚██╗██║██║   ██║██╔══╝     ██║   ██╔══██║██╔══╝  ██╔══██╗╚██╗ ██╔╝██║██║╚██╔╝██║",
	"██║ ╚████║╚██████╔╝███████╗   ██║   ██║  ██║███████╗██║  ██║ ╚████╔╝ ██║██║ ╚═╝ ██║",
	"╚═╝  ╚═══╝ ╚═════╝ ╚══════╝   ╚═╝   ╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝  ╚═══╝  ╚═╝╚═╝     ╚═╝",
}, "\n")

local _wordmark_narrow = table.concat({
	"",
	"─── N O E T H E R V I M ───",
	"",
}, "\n")

--- The widest wordmark the window can hold. Snacks centres the block and
--- does not wrap it (`preset.header` is a plain string, read at render), so
--- anything wider than the window loses its right-hand letters -- on this
--- one that would leave "NOETHERV". Resolved once, when the spec loads:
--- the dashboard is a startup surface, and a terminal resized afterwards
--- has already moved past it.
local function _header()
	return vim.o.columns >= 87 and _wordmark or _wordmark_narrow
end

--- `dashboard.icons` from lua/user/config.lua: `true` keeps each entry's
--- icon, a table keeps them and puts yours in by entry key, anything else
--- drops the icon column. Off by default: the glyphs need a Nerd Font, and
--- a menu of keys and names reads the same without one.
---@return boolean|table<string, string>
local function icons()
	local v = vim.tbl_get(require("noethervim.config").get(), "dashboard", "icons")
	return (v == true or type(v) == "table") and v or false
end

--- The key that opens Lazy from anywhere, read from the live keymaps so a
--- rebind of yours is what the dashboard names.
---@return string?
local function lazy_key()
	local best
	for _, km in ipairs(vim.api.nvim_get_keymap("n")) do
		if (km.rhs or ""):lower() == "<cmd>lazy<cr>" and (not best or #km.lhs < #best) then best = km.lhs end
	end
	return best and vim.fn.keytrans(vim.api.nvim_replace_termcodes(best, true, true, true))
end

return {
	{
		"folke/snacks.nvim",
		opts = {
			-- `opts = { dashboard = { enabled = false } }` on snacks in
			-- lua/user/plugins/ turns it off. See :help noethervim-dashboard.
			dashboard = {
				enabled = true,
				preset = {
					header = _header(),
					keys = {
						{ icon = "󰏫 ", key = "i", desc = "New File (insert)",  action = ":ene | startinsert" },
						{ icon = "󰝒 ", key = "e", desc = "New File (normal)",  action = ":ene" },
						{ icon = "󰈞 ", key = "f", desc = "Find File",          action = function() require("noethervim.pick").open("files") end },
						{ icon = "󰋚 ", key = "o", desc = "Old Files",          action = function() require("noethervim.pick").open("recent") end },
						{ icon = "󰉋 ", key = ".", desc = "Browse Directory",   action = ":e ." },
						{ icon = "󰦛 ", key = "r", desc = "Restore Session",    action = ":lua require('persistence').load({ last = true })" },
						{ icon = "󰒓 ", key = "c", desc = "Config",             action = ":e $MYVIMRC" },
						{ icon = "󰒲 ", key = "l", desc = "Lazy",               action = ":Lazy" },
						{ icon = "󰈆 ", key = "q", desc = "Quit",               action = ":qa" },
					},
				},
				-- Run by snacks at each opening, on a copy of these options and
				-- after your keymaps and every bundle's entries exist: the Lazy
				-- entry names the key that opens it from anywhere, and the icons
				-- follow `dashboard.icons`. An entry without one gets no icon
				-- column from snacks, rather than a blank one.
				config = function(opts)
					local key, want = lazy_key(), icons()
					local keys = opts.preset.keys
					for _, item in ipairs(type(keys) == "table" and keys or {}) do
						if key and item.action == ":Lazy" then item.desc = ("Lazy  (%s anywhere)"):format(key) end
						if not want then
							item.icon = nil
						elseif type(want) == "table" and type(want[item.key]) == "string" then
							item.icon = want[item.key]
						end
					end
				end,
				sections = {
					{ section = "header" },
					{ section = "keys", gap = 1, padding = 1 },
					-- Registered in snacks.lua's config, once snacks is set up.
					{ section = "noether_footer", padding = 1 },
				},
			},
		},
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("snacks.nvim", {}, {
			startup = { ["dashboard.command"] = function()
				-- :Dashboard brings the dashboard back without touching your
				-- buffers (:Reset closes them first). Yields to a :Dashboard of
				-- yours, or one from dashboard-nvim.
				require("noethervim.default").command("Dashboard", function()
					require("snacks").dashboard()
				end, { desc = "open the dashboard" })
			end, ["dashboard.wipe-guard"] = function()
				-- Workaround for snacks.nvim #2724: the dashboard registers one handler
				-- on both BufDelete and BufWipeout that calls nvim_del_augroup_by_id.
				-- When the bufhidden=wipe dashboard buffer is replaced (e.g. selecting
				-- a file from Snacks.picker.recent()), both events fire in sequence and
				-- the second call errors with E367. We hook the User SnacksDashboardOpened
				-- event (fired after dashboard:init registers the buggy autocmd) and
				-- replace it with a pcall'd version. FileType won't work here because
				-- snacks sets `eventignore=all` while setting the buffer's filetype.
				-- Remove once PR #2725 merges.
				vim.api.nvim_create_autocmd("User", {
					pattern = "SnacksDashboardOpened",
					callback = function()
						for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
							if vim.bo[bufnr].filetype == "snacks_dashboard" then
								for _, ac in ipairs(vim.api.nvim_get_autocmds({
									event = { "BufDelete", "BufWipeout" },
									buffer = bufnr,
								})) do
									pcall(vim.api.nvim_del_autocmd, ac.id)
								end
								local augroup = vim.api.nvim_create_augroup("snacks_dashboard", { clear = false })
								vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
									buffer = bufnr,
									callback = function()
										vim.api.nvim_exec_autocmds("User", {
											pattern = "SnacksDashboardClosed",
											modeline = false,
										})
										pcall(vim.api.nvim_del_augroup_by_id, augroup)
									end,
								})
							end
						end
					end,
				})
			end },
		}) } },
	},
}
