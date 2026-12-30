---@bundle flash
---@desc labelled jump targets
---@about S labels every match on screen, so a jump is one keystroke rather
---       than a count; it has operator-pending and treesitter variants. f, t,
---       F and T show their targets, reach past the line and repeat with the
---       same key. <C-s> while searching with / or ? labels the matches too.
---@requires none
-- NoetherVim bundle: Flash (enhanced motion)
-- Enable with: { import = "noethervim.bundles.navigation.flash" }
--
--   S          -- jump to label  (normal mode)
--   r          -- remote flash   (operator-pending)
--   R          -- treesitter search  (operator-pending, visual)
--   <c-s>      -- labels on the matches of a / or ? search, on and off
--   f t F T    -- flash's own, except where you mapped the key

return {
	{
		"folke/flash.nvim",
		event = "VeryLazy",
		opts = function(_, opts)
			local rows = require("noethervim.keymaps.rows")
			opts.modes = opts.modes or {}
			local char = opts.modes.char or {}
			opts.modes.char = char
			local keys = {}
			for k, lhs in pairs(char.keys or { "f", "F", "t", "T", ";", "," }) do
				local free = true
				for _, mode in ipairs({ "n", "x", "o" }) do
					local row = { lhs, owner = "flash.nvim", set = "remaps", desc = "flash " .. lhs }
					free = free and rows.free(row, mode)
				end
				if free then keys[type(k) == "string" and k or lhs] = lhs end
			end
			-- flash merges this over its own list, which an empty table leaves.
			if next(keys) then char.keys = keys else char.enabled = false end
			return opts
		end,
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("flash.nvim", {
			{ "S",    function() require("flash").jump()              end, mode = { "n" },          desc = "Flash jump", set = "remaps" },
			{ "r",    function() require("flash").remote()            end, mode = "o",               desc = "Flash remote" },
			{ "R",    function() require("flash").treesitter_search() end, mode = { "o", "x" },      desc = "Flash treesitter search", set = "remaps" },
			{ "<c-s>", function() require("flash").toggle()           end, mode = { "c" },           desc = "Toggle flash" },
		}) } },
	},
}
