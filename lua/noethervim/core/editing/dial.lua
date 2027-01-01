-- NoetherVim plugin: Enhanced Increment
--  ╔══════════════════════════════════════════════════════════╗
--  ║                    Enhanced increment                    ║
--  ╚══════════════════════════════════════════════════════════╝
-- Extends <C-a>/<C-x> beyond plain numbers: booleans, dates, operators, etc.
--
-- Override the augend groups via a user plugin spec:
--   { "monaqa/dial.nvim", opts = { groups = { default = { ... } } } }

--- Where the checkbox of a list item is, wherever the cursor is on its line.
---@param line string
---@return { from: integer, to: integer }?
local function find_checkbox(line)
	local item = line:match("^[%s>]*[-*+]%s+()") or line:match("^[%s>]*%d+[.)]%s+()")
	if item and line:find("^%[[ xX]%]%f[%s%z]", item) then return { from = item, to = item + 2 } end
end

return {
	{
		"monaqa/dial.nvim",
		version = "*",
		-- Loaded by the first key below, through require("dial.map").
		lazy = true,
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("dial.nvim", {
			{ "<C-a>",  function() require("dial.map").manipulate("increment", "normal")  end, desc = "increment", set = "remaps" },
			{ "<C-x>",  function() require("dial.map").manipulate("decrement", "normal")  end, desc = "decrement", set = "remaps" },
			{ "g<C-a>", function() require("dial.map").manipulate("increment", "gnormal") end, desc = "increment (sequential)", set = "remaps" },
			{ "g<C-x>", function() require("dial.map").manipulate("decrement", "gnormal") end, desc = "decrement (sequential)", set = "remaps" },
			{ "<C-a>",  function() require("dial.map").manipulate("increment", "visual")  end, mode = "x", desc = "increment", set = "remaps" },
			{ "<C-x>",  function() require("dial.map").manipulate("decrement", "visual")  end, mode = "x", desc = "decrement", set = "remaps" },
			{ "g<C-a>", function() require("dial.map").manipulate("increment", "gvisual") end, mode = "x", desc = "increment (sequential)", set = "remaps" },
			{ "g<C-x>", function() require("dial.map").manipulate("decrement", "gvisual") end, mode = "x", desc = "decrement (sequential)", set = "remaps" },
			{ "<CR>", function()
				if not (vim.bo.modifiable and find_checkbox(vim.api.nvim_get_current_line())) then return "<CR>" end
				return require("dial.map").inc_normal("checkbox")
			end, ft = "markdown", expr = true, desc = "toggle checkbox", set = "remaps" },
		}) } },
		opts = {},
		config = function(_, opts)
			local augend = require("dial.augend")

			local checkbox = augend.user.new({
				find = find_checkbox,
				add = function(text, addend)
					if addend % 2 == 0 then return { text = text } end
					return { text = text == "[ ]" and "[x]" or "[ ]" }
				end,
			})

			local groups = vim.tbl_deep_extend("force", {
				default = {
					augend.integer.alias.decimal_int,
					augend.integer.alias.hex,
					augend.integer.alias.binary,
					augend.date.alias["%Y-%m-%d"],
					augend.date.alias["%Y/%m/%d"],
					augend.date.alias["%m/%d"],
					augend.constant.alias.bool,
					augend.constant.new({ elements = { "and", "or" },  word = true, cyclic = true }),
					augend.constant.new({ elements = { "&&",  "||" },  word = false, cyclic = true }),
					augend.constant.new({ elements = { "==",  "!=" },  word = false, cyclic = true }),
					augend.constant.new({ elements = { "yes", "no" },  word = true, cyclic = true }),
					augend.constant.new({ elements = { "True", "False" }, word = true, cyclic = true }),
					augend.semver.alias.semver,
				},
				-- What <CR> uses, so that it never changes a number on the line.
				checkbox = { checkbox },
			}, opts.groups or {})

			-- Everything in the default group, heading levels and checkboxes.
			groups.markdown = groups.markdown
				or vim.list_extend({ augend.misc.alias.markdown_header, checkbox }, groups.default)

			local augends = require("dial.config").augends
			augends:register_group(groups)
			augends:on_filetype({ markdown = groups.markdown })
		end,
	},
}
