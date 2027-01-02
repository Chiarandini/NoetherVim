---@bundle repl
---@desc send code to an interactive interpreter
---@companion repl
---@about iron.nvim keeps a REPL beside the buffer and sends lines, selections
---       or whole files to it. Works with any interpreter; you supply the
---       binary for the language you are using.
---@requires note="a REPL for your language"
---          why="iron.nvim drives an external interpreter"
---          install="python3, ipython, ghci, node, ... whichever you send code to"
-- NoetherVim bundle: REPL
-- Enable with: { import = "noethervim.bundles.tools.repl" }
--
-- Provides iron.nvim -- interactive REPL for any language.
--   <leader>rs   start REPL
--   <leader>rr   restart REPL
--   <leader>rF   focus REPL           (capital F; <leader>rf is reserved for run-file)
--   <leader>rh   hide REPL
--
-- Send-to-REPL keymaps use <localleader>s* (motion, visual, file, line).

return {
	{
		"Vigemus/iron.nvim",
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("iron.nvim", {
			{ "<leader>rs", "<cmd>IronRepl<cr>",    desc = "REPL [s]tart" },
			{ "<leader>rr", "<cmd>IronRestart<cr>", desc = "REPL [r]estart" },
			{ "<leader>rF", "<cmd>IronFocus<cr>",   desc = "REPL [F]ocus" },
			{ "<leader>rh", "<cmd>IronHide<cr>",    desc = "REPL [h]ide" },
		}) } },
		cmd = { "IronRepl", "IronHide", "IronFocus", "IronRestart" },
		opts = {
			config = {
				scratch_repl = true,
				repl_definition = {
					sh     = { command = { vim.o.shell } },
				},
				highlight        = { italic = true },
				ignore_blank_lines = true,
			},
			keymaps = {
				send_motion       = "<localleader>sc",
				visual_send       = "<localleader>sc",
				send_file         = "<localleader>sf",
				send_line         = "<localleader>sl",
				send_until_cursor = "<localleader>su",
				send_mark         = "<localleader>sm",
				mark_motion       = "<localleader>mc",
				mark_visual       = "<localleader>mc",
				remove_mark       = "<localleader>md",
				cr                = "<localleader>s<cr>",
				interrupt         = "<localleader>s<space>",
				exit              = "<localleader>sq",
				clear             = "<localleader>cl",
			},
		},
		config = function(_, opts)
			opts.config.repl_definition.python = opts.config.repl_definition.python or {
				-- The project's, so that `import` finds what the project has.
				-- iron asks again when it sends, and does not say for which file.
				command = function(meta)
					local buf = type(meta) == "table" and meta.current_bufnr or 0
					return { require("noethervim.languages.python.project").find(vim.api.nvim_buf_get_name(buf)).exe }
				end,
				format  = require("iron.fts.common").bracketed_paste_python,
			}
			opts.config.repl_open_cmd = opts.config.repl_open_cmd or require("iron.view").bottom(15)
			-- iron maps these itself, once it is loaded: not over yours.
			local visual = { visual_send = true, mark_visual = true }
			for name, lhs in pairs(opts.keymaps) do
				local row = { lhs, owner = "iron.nvim", desc = "iron " .. name }
				if lhs and not require("noethervim.keymaps.rows").free(row, visual[name] and "x" or "n") then
					opts.keymaps[name] = nil
				end
			end
			require("iron.core").setup(opts)
			-- iron's Visual keys are Select's too, where a "," over a snippet
			-- placeholder is typed text and would wait for the rest of the key.
			for name in pairs(visual) do
				if opts.keymaps[name] then pcall(vim.keymap.del, "s", opts.keymaps[name]) end
			end
		end,
	},
}
