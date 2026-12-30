---@bundle minimap
---@desc sidebar minimap with git and diagnostic marks
---@about A minimap down the side of the window carrying diagnostics, git
---       signs and search highlights. Off until you toggle it, for every
---       window, one window or one buffer.
---@requires none
-- NoetherVim bundle: Minimap
-- Enable with: { import = "noethervim.bundles.ui.minimap" }
--
-- Displays a minimap sidebar with diagnostics, git signs, and search highlights.
-- To have it from the start: opts = { auto_enable = true }, lazy = false.
--
-- Key bindings:
--   <c-w>m      -- toggle minimap globally
--   <leader>mwt -- toggle for current window
--   <leader>mbt -- toggle for current buffer

return {
	{
		---@module "neominimap.config.meta"
		"Isrothy/neominimap.nvim",
		cmd = "Neominimap",
		specs = {
			{ "which-key.nvim", optional = true, opts = require("noethervim.util").labels({ { "<leader>m", icon = { icon = require("noethervim.util").icons.map, color = "blue" }, group = "minimap" } }) },
			{ "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("neominimap.nvim", {
				{ "<c-w>m",      "<cmd>Neominimap Toggle<cr>",      desc = "Toggle minimap" },
				{ "<leader>mo",  "<cmd>Neominimap Enable<cr>",      desc = "Minimap on" },
				{ "<leader>mc",  "<cmd>Neominimap Disable<cr>",     desc = "Minimap off" },
				{ "<leader>mf",  "<cmd>Neominimap Focus<cr>",       desc = "Focus minimap" },
				{ "<leader>mu",  "<cmd>Neominimap Unfocus<cr>",     desc = "Unfocus minimap" },
				{ "<leader>ms",  "<cmd>Neominimap ToggleFocus<cr>", desc = "Toggle minimap focus" },
				{ "<leader>mwt", "<cmd>Neominimap WinToggle<cr>",   desc = "Toggle minimap (window)" },
				{ "<leader>mwr", "<cmd>Neominimap WinRefresh<cr>",  desc = "Refresh minimap (window)" },
				{ "<leader>mwo", "<cmd>Neominimap WinEnable<cr>",   desc = "Minimap on (window)" },
				{ "<leader>mwc", "<cmd>Neominimap WinDisable<cr>",  desc = "Minimap off (window)" },
				{ "<leader>mbt", "<cmd>Neominimap BufToggle<cr>",   desc = "Toggle minimap (buffer)" },
				{ "<leader>mbr", "<cmd>Neominimap BufRefresh<cr>",  desc = "Refresh minimap (buffer)" },
				{ "<leader>mbo", "<cmd>Neominimap BufEnable<cr>",   desc = "Minimap on (buffer)" },
				{ "<leader>mbc", "<cmd>Neominimap BufDisable<cr>",  desc = "Minimap off (buffer)" },
			}, {
				-- neominimap has no setup(): it reads `vim.g.neominimap` as it
				-- loads, and takes a function there. The global returns this
				-- spec's opts merged with yours, so opts work as on any plugin.
				g = { neominimap = require("noethervim.util").opts_of("neominimap.nvim") },
			}) },
		},
		-- Empty, so lazy does not call the setup() neominimap lacks.
		config = function() end,
		opts = {
			auto_enable          = false,
			log_level            = vim.log.levels.OFF,
			notification_level   = vim.log.levels.INFO,
			log_path             = vim.fn.stdpath("data") .. "/neominimap.log",
			exclude_filetypes    = { "help", "tex" },
			exclude_buftypes     = { "nofile", "nowrite", "quickfix", "terminal", "prompt" },
			buf_filter           = function() return true end,
			win_filter           = function() return true end,
			x_multiplier         = 4,
			y_multiplier         = 1,
			delay                = 200,
			sync_cursor          = true,
			click                = { enabled = true, auto_switch_focus = true },
			diagnostic = {
				enabled  = true,
				severity = vim.diagnostic.severity.WARN,
				mode     = "line",
				priority = { ERROR = 100, WARN = 90, INFO = 80, HINT = 70 },
			},
			git        = { enabled = true, mode = "sign", priority = 6 },
			search     = { enabled = true, mode = "line", priority = 20 },
			treesitter = { enabled = true, priority = 200 },
			fold       = { enabled = true },
			-- The floating minimap (the default layout).
			float = {
				minimap_width = 20,
				margin        = { right = 0, top = 0, bottom = 0 },
				z_index       = 1,
				window_border = "single",
			},
		},
	},
}
