-- NoetherVim plugin: Code Runner
--  ╔══════════════════════════════════════════════════════════╗
--  ║                       code runner                        ║
--  ╚══════════════════════════════════════════════════════════╝
-- Run the current file in a float, or send it to a betterTerm terminal.
--
-- What each language runs is not decided here: it comes from
-- `noethervim.run`, which the task-runner bundle asks too.

local run = require("noethervim.run")

--- Show `cmd` in code_runner's float.
---
--- code_runner appends the buffer path to any command it did not substitute a
--- `$var` into, which would duplicate the filename our command already
--- carries. `$end` expands to the empty string and counts as a substitution,
--- so it suppresses that append without adding anything.
---@param r noethervim.Run
local function float(r)
	require("code_runner.commands").run_from_fn(("cd %s && %s $end"):format(vim.fn.shellescape(r.cwd), r.cmd))
end

run.launch = run.launch or float

-- `:RunCode` looks the filetype up in the table it was given, so every
-- language noethervim.run answers for has to be in it.
local filetype = {}
for _, ft in ipairs(require("noethervim.language").filetypes(true)) do
	filetype[ft] = function()
		local err = run.save(vim.api.nvim_get_current_buf())
		local cmd, cwd, reason
		if not err then cmd, cwd, reason = run.command("file", 0) end
		if not cmd then
			vim.notify(require("noethervim.util").shown(err or reason or "Nothing to run here."), vim.log.levels.WARN)
			return nil
		end
		---@cast cwd string run.command returns a directory with every command
		return ("cd %s && %s $end"):format(vim.fn.shellescape(cwd), cmd)
	end
end

return { 'CRAG666/code_runner.nvim',
	cmd = { "RunCode", "RunFile", "RunProject", "RunClose", "CRFiletype", "CRProjects" },
	specs = { { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({ { "<leader>r", icon = { icon = require("noethervim.util").icons.run, color = "yellow" }, group = "Run/REPL" } }) }, { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("code_runner.nvim", {
		{ '<leader>rc', function() run.start("file", float) end, desc = 'run [c]ode' },
		{ '<leader>ra', function() run.ask_args() end, desc = 'run [a]rguments' },
	}) } },
	opts = {
		mode = 'float',
		float = { border = "double" },
		filetype = filetype,
	},
}
