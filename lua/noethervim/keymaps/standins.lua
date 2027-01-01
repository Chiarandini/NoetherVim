-- Sourced by after/plugin/noethervim.lua, never required: stand-ins for the
-- run, test and debug keys whose bundle is off.
--
-- The manual and the lessons teach `<Leader>rf`, `<Leader>tt`, `<Leader>db`.
-- Without their bundle nothing is mapped there, and Vim runs what is left of
-- the key: `rf` replaces a character, `dd` deletes the line. A stand-in says
-- which bundle the key needs instead.
--
-- Mapped after your files have run and every start plugin is set up, and only
-- where nothing is: not on a key that has a mapping, and not under a shorter
-- mapping, which a longer one would make wait for 'timeoutlen'.

local meta = require("noethervim.catalog.meta")
local enabled = meta.enabled()

--- What the key would do, from a description written for the bundle.
local function purpose(desc)
	return (desc:gsub("^DAP: ", "debugger: "):gsub("%[(.-)%]", "%1"))
end

---@type table<string, table[]> the mappings of a mode, read once
local maps = {}
local function taken(mode, lhs)
	maps[mode] = maps[mode] or vim.api.nvim_get_keymap(mode)
	local raw = vim.keycode(lhs)
	for _, m in ipairs(maps[mode]) do
		if vim.startswith(raw, m.lhsraw) or m.lhsrawalt == raw then return true end
	end
	return false
end

for _, key in ipairs(require("noethervim.catalog.keys")) do
	local off = vim.tbl_filter(function(b) return not enabled[b] end, key.needs)
	if #off > 0 and not taken(key.mode, key.lhs) then
		local names = table.concat(vim.tbl_map(function(b) return b:match("[^.]+$") end, off), " and ")
		local bundles = names .. (#off > 1 and " bundles" or " bundle")
		vim.keymap.set(key.mode, key.lhs, function()
			vim.notify(("%s (%s) needs the %s. :NoetherVim language sets up run, test and debug for this file's language.")
				:format(require("noethervim.util").shown(key.lhs), purpose(key.desc), bundles), vim.log.levels.WARN,
				{ title = "NoetherVim" })
		end, { desc = ("%s (needs the %s)"):format(purpose(key.desc), bundles) })
	end
end
