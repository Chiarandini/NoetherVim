-- NoetherVim plugin: Git Setup
--  ╔══════════════════════════════════════════════════════════╗
--  ║                        Git setup                         ║
--  ╚══════════════════════════════════════════════════════════╝
-- Core: gitsigns only -- hunk navigation ([h/]h) and staging are distro conventions.
-- fugitive and flog live in noethervim.bundles.tools.git.
--
-- Override via: { "lewis6991/gitsigns.nvim", opts = { ... } }

-- The keys are global rows rather than maps made in `on_attach`, so yours win
-- as they do everywhere else. In a buffer git does not track they do nothing.

--- A gitsigns action, loaded on the first press.
---@param action string
local function gs(action, ...)
	local args = { ... }
	return function() require("gitsigns")[action](unpack(args)) end
end

--- An action on the selected lines.
---@param action string
local function on_lines(action)
	return function() require("gitsigns")[action]({ vim.fn.line("."), vim.fn.line("v") }) end
end

--- Vim's own `]c` / `[c` in a diff, and a hunk motion elsewhere.
---@param lhs string
---@param direction "next"|"prev"
local function change(lhs, direction)
	return function()
		if vim.wo.diff then return lhs end
		vim.schedule(gs("nav_hunk", direction))
		return "<Ignore>"
	end
end

return {
	{ -- git gutter signs, hunk navigation and staging
		"lewis6991/gitsigns.nvim",
		event = "VeryLazy",
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("gitsigns.nvim", {
			{ "]c", change("]c", "next"), expr = true, set = "remaps", desc = "next hunk" },
			{ "[c", change("[c", "prev"), expr = true, set = "remaps", desc = "previous hunk" },
			-- [h/]h: navigate hunks (directional convention)
			{ "[h", gs("nav_hunk", "prev"), desc = "previous hunk" },
			{ "]h", gs("nav_hunk", "next"), desc = "next hunk" },
			{ "[oH", gs("toggle_deleted", true),  desc = "show deleted lines" },
			{ "]oH", gs("toggle_deleted", false), desc = "hide deleted lines" },
			{ "[og", gs("toggle_current_line_blame", true),  desc = "show line blame" },
			{ "]og", gs("toggle_current_line_blame", false), desc = "hide line blame" },

			{ "<leader>hs", gs("stage_hunk"),       desc = "stage hunk" },
			{ "<leader>hr", gs("reset_hunk"),       desc = "reset hunk" },
			{ "<leader>hs", on_lines("stage_hunk"), mode = "x", desc = "stage selected lines" },
			{ "<leader>hr", on_lines("reset_hunk"), mode = "x", desc = "reset selected lines" },
			{ "<leader>hS", gs("stage_buffer"),     desc = "stage buffer" },
			{ "<leader>hu", gs("undo_stage_hunk"),  desc = "undo stage hunk" },
			{ "<leader>hR", gs("reset_buffer"),     desc = "reset buffer" },
			{ "<leader>hp", gs("preview_hunk"),     desc = "preview hunk" },
			{ "<leader>hb", gs("blame_line", { full = true }), desc = "blame line" },
			{ "<leader>hd", gs("diffthis"),         desc = "diff this" },
			{ "<leader>hD", gs("diffthis", "~"),    desc = "diff with ~" },
			{ "ih", ":<C-U>Gitsigns select_hunk<CR>", mode = { "o", "x" }, desc = "in hunk" },
		}) }, { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({
			{ "<leader>h", icon = { icon = require("noethervim.util").icons.git, color = "yellow" }, group = "hunk (gitsigns)" },
			{ "[oH", icon = { icon = require("noethervim.util").icons.options_on, color = "yellow" },  desc = "show deleted hunks (gitsigns)" },
			{ "]oH", icon = { icon = require("noethervim.util").icons.options_off, color = "yellow" }, desc = "hide deleted hunks (gitsigns)" },
			{ "[og", icon = { icon = require("noethervim.util").icons.options_on, color = "yellow" },  desc = "git blame ON (gitsigns)" },
			{ "]og", icon = { icon = require("noethervim.util").icons.options_off, color = "yellow" }, desc = "git blame OFF (gitsigns)" },
		 }) } },
		opts = {},
	},
}
