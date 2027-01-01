---@bundle better-term
---@desc named and numbered terminal windows
---@about Terminals you can name, number and return to, rather than one
---       anonymous split. Includes a floating terminal, and bindings to
---       toggle the primary terminal from normal and terminal mode, or select one
---       by number.
---@requires none
-- NoetherVim bundle: Better Terminal
-- Enable with: { import = "noethervim.bundles.terminal.better-term" }
--
-- Provides:
--   betterTerm.nvim  -- named, numbered terminal windows
--   floaterm         -- floating terminal (nvzone/floaterm, note: still beta)
--
-- Key bindings:
--   <c-w><c-t>     -- open/toggle primary terminal  (normal + terminal mode)
--   <localleader>t -- select a terminal by number    (normal mode)

return {
	{
		"nvzone/floaterm",
		cmd          = "FloatermToggle",
		dependencies = "nvzone/volt",
		opts         = {},
	},
	{
		"CRAG666/betterTerm.nvim",
		event  = "TermOpen",
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("betterTerm.nvim", {
			{
				"<c-w><c-t>",
				function() require("betterTerm").open() end,
				mode = { "n", "t" },
				desc = "Open terminal",
			},
			{
				"<localleader>t",
				function() require("betterTerm").select() end,
				desc = "Select terminal",
			},
			-- The file's run command from the code runner, sent to terminal 1.
			{
				"<leader>rT",
				function()
					require("noethervim.run").start("file", function(r)
						local cmd = ("cd %s && %s"):format(vim.fn.shellescape(r.cwd), r.cmd)
						require("betterTerm").send(cmd, 1, { clean = false, interrupt = true })
					end)
				end,
				desc = "run in [T]erminal (betterTerm)",
			},
		}) } },
		config = function(_, opts)
			require("betterTerm").setup(opts)
		end,
	},
}
