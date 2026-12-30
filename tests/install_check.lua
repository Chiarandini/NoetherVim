-- What a first launch leaves behind: every plugin installed and built, core's
-- parsers and Mason tools in place, and nothing in the health report that is
-- an error. For a session started on a fresh install, in a real terminal:
--
--   INSTALL_RESULT=/tmp/result nvim "+luafile tests/install_check.lua"
--
-- .github/workflows/install.yml runs it after the README's own commands. It
-- waits for what installs in the background, writes one line per problem and
-- `done`, and quits.

local BUDGET_MS = 300000
local problems = {}

--- Mason makes a package's directory when it starts on it, and calls that
--- installed.
local function installed(name)
	local ok, pkg = pcall(require("mason-registry").get_package, name)
	return ok and pkg:is_installed() and not pkg:is_installing()
end

local function missing_parsers()
	local opts = require("noethervim.util").opts_of("nvim-treesitter")()
	return vim.tbl_filter(function(lang)
		return not vim.tbl_contains(require("nvim-treesitter").get_installed(), lang)
	end, opts.ensure_installed)
end

local function missing_servers()
	local opts = require("noethervim.util").opts_of("nvim-lspconfig")()
	local package_of = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package
	return vim.tbl_filter(function(name)
		return not installed(package_of[name])
	end, opts.ensure_installed)
end

local function missing_tools()
	return vim.tbl_filter(function(name)
		return not installed(name)
	end, vim.tbl_keys(require("noethervim.util.mason_install").asked))
end

local function check()
	-- Formatters are asked for when conform.nvim loads, on the first save.
	require("lazy").load({ plugins = { "conform.nvim" } })
	vim.wait(BUDGET_MS, function()
		return #missing_parsers() + #missing_servers() + #missing_tools() == 0
	end, 1000)
	for what, names in pairs({ parser = missing_parsers(), server = missing_servers(), tool = missing_tools() }) do
		for _, name in ipairs(names) do problems[#problems + 1] = what .. " not installed: " .. name end
	end
	for name, plugin in pairs(require("lazy.core.config").plugins) do
		if not plugin._.installed then problems[#problems + 1] = "plugin not installed: " .. name end
		for _, task in ipairs(plugin._.tasks or {}) do
			if task:has_errors() then
				problems[#problems + 1] = ("%s failed for %s: %s"):format(task.name, name, task:output(vim.log.levels.ERROR))
			end
		end
	end
	-- The report is written after the command returns.
	vim.cmd("checkhealth noethervim")
	if not vim.wait(10000, function() return vim.bo.filetype == "checkhealth" end) then
		problems[#problems + 1] = "no health report"
	end
	for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
		if line:find("ERROR", 1, true) then problems[#problems + 1] = "health: " .. line end
	end
end

vim.defer_fn(function()
	local ok, err = xpcall(check, debug.traceback)
	if not ok then problems[#problems + 1] = "the check raised: " .. err end
	problems[#problems + 1] = "done"
	vim.fn.writefile(problems, vim.env.INSTALL_RESULT)
	vim.cmd("qa!")
end, 3000)
