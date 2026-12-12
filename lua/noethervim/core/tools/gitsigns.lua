-- NoetherVim plugin: Git Setup
--  ╔══════════════════════════════════════════════════════════╗
--  ║                        Git setup                         ║
--  ╚══════════════════════════════════════════════════════════╝
-- Core: gitsigns only -- hunk navigation ([h/]h) and staging are distro conventions.
-- fugitive and flog live in noethervim.bundles.tools.git.
--
-- Override via: { "lewis6991/gitsigns.nvim", opts = { ... } }

return {
	{ -- git gutter signs, hunk navigation and staging
		"lewis6991/gitsigns.nvim",
		event = "VeryLazy",
		specs = { { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({ 
			{ "<leader>h", icon = { icon = require("noethervim.util").icons.git, color = "yellow" }, group = "hunk (gitsigns)" },
			{ "[oH", icon = { icon = require("noethervim.util").icons.options_on, color = "yellow" },  desc = "show deleted hunks (gitsigns)" },
			{ "]oH", icon = { icon = require("noethervim.util").icons.options_off, color = "yellow" }, desc = "hide deleted hunks (gitsigns)" },
			{ "[og", icon = { icon = require("noethervim.util").icons.options_on, color = "yellow" },  desc = "git blame ON (gitsigns)" },
			{ "]og", icon = { icon = require("noethervim.util").icons.options_off, color = "yellow" }, desc = "git blame OFF (gitsigns)" },
		 }) } },
		opts = {},
		config = function(_, opts)
			local user_on_attach = opts.on_attach
			opts.on_attach = function(bufnr)
					local gs = package.loaded.gitsigns

					local function map(mode, l, r, opts)
						opts = opts or {}
						opts.buf = bufnr
						vim.keymap.set(mode, l, r, opts)
					end

					map("n", "]c", function()
						if vim.wo.diff then return "]c" end
						vim.schedule(function() gs.next_hunk() end)
						return "<Ignore>"
					end, { expr = true, desc = "next hunk" })

					map("n", "[c", function()
						if vim.wo.diff then return "[c" end
						vim.schedule(function() gs.prev_hunk() end)
						return "<Ignore>"
					end, { expr = true, desc = "previous hunk" })

					-- [h/]h: navigate hunks (directional convention)
					map("n", "[h", function() vim.schedule(function() gs.prev_hunk() end) end, { desc = "previous hunk" })
					map("n", "]h", function() vim.schedule(function() gs.next_hunk() end) end, { desc = "next hunk" })
					-- [oH/]oH: toggle show-deleted
					map("n", "[oH", function() gs.toggle_deleted(true)  end, { desc = "show deleted lines" })
					map("n", "]oH", function() gs.toggle_deleted(false) end, { desc = "hide deleted lines" })
					-- [og/]og: toggle current-line blame
					map("n", "[og", function() gs.toggle_current_line_blame(true)  end, { desc = "show line blame" })
					map("n", "]og", function() gs.toggle_current_line_blame(false) end, { desc = "hide line blame" })

					map("n", "<leader>hs", gs.stage_hunk,       { desc = "stage hunk" })
					map("n", "<leader>hr", gs.reset_hunk,       { desc = "reset hunk" })
					map("v", "<leader>hs", function()
						gs.stage_hunk({ vim.fn.line("."), vim.fn.line("v") })
					end, { desc = "stage selected lines" })
					map("v", "<leader>hr", function()
						gs.reset_hunk({ vim.fn.line("."), vim.fn.line("v") })
					end, { desc = "reset selected lines" })
					map("n", "<leader>hS", gs.stage_buffer,      { desc = "stage buffer" })
					map("n", "<leader>hu", gs.undo_stage_hunk,   { desc = "undo stage hunk" })
					map("n", "<leader>hR", gs.reset_buffer,      { desc = "reset buffer" })
					map("n", "<leader>hp", gs.preview_hunk,      { desc = "preview hunk" })
					map("n", "<leader>hb", function()
						gs.blame_line({ full = true })
					end, { desc = "blame line" })
					map("n", "<leader>hd", gs.diffthis,           { desc = "diff this" })
					map("n", "<leader>hD", function()
						gs.diffthis("~")
					end, { desc = "diff with ~" })
					map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", { desc = "in hunk" })
					if user_on_attach then user_on_attach(bufnr) end
			end
			require("gitsigns").setup(opts)
		end,
	},
}
