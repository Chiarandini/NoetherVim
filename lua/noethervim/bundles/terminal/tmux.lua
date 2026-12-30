---@bundle tmux
---@desc one set of keys for Neovim windows and tmux panes
---@about <C-h/j/k/l> moves between Neovim windows and tmux panes without
---       caring which is which, and <C-\> goes back to the last one. tmux
---       needs the matching bindings: see vim-tmux-navigator's README.
---@requires exe=tmux label="tmux" why="the panes to move between"
---          install="brew install tmux, or your package manager"
-- NoetherVim bundle: Tmux integration
-- Enable with: { import = "noethervim.bundles.terminal.tmux" }
--
-- Provides:
--   vim-tmux-navigator:     seamless navigation between Neovim and tmux panes
--                            (<C-h/j/k/l> to move between splits and panes)

-- The keys are rows, in Normal mode. The plugin's own maps are off: they are
-- made over yours when it loads, and the terminal-mode ones send Vim's
-- `<C-w>:`, which reaches the program in a Neovim terminal as typed text.

return {
	{
		"christoomey/vim-tmux-navigator",
		cmd = { "TmuxNavigateLeft", "TmuxNavigateDown", "TmuxNavigateUp", "TmuxNavigateRight", "TmuxNavigatePrevious" },
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("vim-tmux-navigator", {
			{ "<c-h>",  "<cmd>TmuxNavigateLeft<cr>",     set = "remaps", silent = true, desc = "window or pane left" },
			{ "<c-j>",  "<cmd>TmuxNavigateDown<cr>",     set = "remaps", silent = true, desc = "window or pane down" },
			{ "<c-k>",  "<cmd>TmuxNavigateUp<cr>",       set = "remaps", silent = true, desc = "window or pane up" },
			{ "<c-l>",  "<cmd>TmuxNavigateRight<cr>",    set = "remaps", silent = true, desc = "window or pane right" },
			{ "<c-\\>", "<cmd>TmuxNavigatePrevious<cr>", silent = true, desc = "last window or pane" },
		}, { g = { tmux_navigator_no_mappings = 1 } }) } },
	},
}
