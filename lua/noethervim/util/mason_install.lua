--- Install the Mason packages a bundle declared it needs.
---
--- Language servers (nvim-lspconfig's `ensure_installed`), formatters, linters
--- and debug adapters all come through here, so there is one opt-out, and one
--- message about a first start instead of two for every tool.
---
--- Enabling a bundle is the opt-in: ask for the Go bundle and you have asked
--- for the Go tools the editor drives.
---
--- Set `vim.g.noethervim_auto_install = false` to decline. For a toolchain
--- managed outside the editor (nix, system packages, a project-local venv), a
--- second copy under Mason is noise at best and a version skew at worst.

local M = {}

--- Every package asked for so far, for `:checkhealth noethervim`.
---@type table<string, true>
M.asked = {}

--- The same for the language servers, by the names lspconfig gives them.
---@type table<string, true>
M.servers = {}

local notice = require("noethervim.util.notice")

local function say(text, level)
	vim.notify(text, level, { title = "NoetherVim", id = "noethervim-install" })
end

-- What this round is installing and how each ended. One round covers every
-- caller, since they all ask within a moment of one another.
local round = { waiting = 0, started = {}, done = {}, failed = {} }
local announce = assert(vim.uv.new_timer())

-- A tool that failed is tried again at every start and spoken of once: with
-- no connection, or no npm, the same message would greet you every time.
local function failed_before(tool) return notice.seen("install-failed:" .. tool) end

-- In the place of a tool: a first start without a connection.
local LIST = "Mason's list of tools"

local shown ---@type fun()?

local function finish()
	if round.waiting > 0 then return end
	if shown then
		shown()
		shown = nil
	end
	local done, failed = round.done, round.failed
	round = { waiting = 0, started = {}, done = {}, failed = {} }
	table.sort(done)
	table.sort(failed)
	local parts = {}
	if #done > 0 then parts[1] = "Installed: " .. table.concat(done, ", ") .. "." end
	if #failed > 0 then
		parts[#parts + 1] = "Could not install " .. table.concat(failed, ", ")
			.. " (`:MasonLog` says why). The next start tries again."
	end
	if #parts == 0 then return end
	announce:stop()
	say(table.concat(parts, "\n"), #failed > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
end

---@param tool string
---@param ok boolean
local function ended(tool, ok)
	local before = failed_before(tool)
	if ok then
		table.insert(round.done, tool)
		if before then notice.forget("install-failed:" .. tool) end
	elseif not before then
		table.insert(round.failed, tool)
		notice.mark("install-failed:" .. tool)
	end
	round.waiting = round.waiting - 1
	finish()
end

---@param tool string
local function started(tool)
	round.waiting = round.waiting + 1
	shown = shown or require("noethervim.statusline.busy").start(function()
		return "installing " .. round.waiting
	end, function() vim.cmd("Mason") end)
	if failed_before(tool) then return end
	table.insert(round.started, tool)
	announce:start(300, 0, vim.schedule_wrap(function()
		if #round.started == 0 then return end
		table.sort(round.started)
		say("Installing " .. table.concat(round.started, ", ") .. " (`:Mason` shows progress).", vim.log.levels.INFO)
	end))
end

--- Queue Mason installs for any of `tools` that are missing.
---
--- Asynchronous and best-effort by design: this runs from a plugin `config`,
--- and neither a missing Mason nor an unknown package name is worth an error
--- on the path that opens a file. `:checkhealth noethervim` is where a tool
--- that never arrived gets reported, from `M.asked`.
---@param tools string[]|nil  Mason package names, each optionally `name@version`
---@param package_of? fun(name: string): string?  Mason's name for one of `tools`, where they go by another.
---  Asked once Mason has its list of packages: a first start has none yet.
function M.ensure(tools, package_of)
	for _, tool in ipairs(tools or {}) do (package_of and M.servers or M.asked)[tool:match("^[^@]+")] = true end
	if vim.g.noethervim_auto_install == false then return end
	if not tools or #tools == 0 then return end

	local ok, registry = pcall(require, "mason-registry")
	if not ok then return end

	registry.refresh(vim.schedule_wrap(function(refreshed)
		local unknown, no_list = {}, false
		for _, entry in ipairs(tools) do
			local tool, version = entry:match("^([^@]+)@?(.*)$")
			if package_of then
				local name = package_of(tool)
				if name then
					tool = name
					M.asked[name] = true
				elseif refreshed then
					unknown[#unknown + 1] = tool
				end
			end
			local found, pkg = pcall(registry.get_package, tool)
			-- Two callers can name one package: codelldb backs both Rust and
			-- C/C++.
			if found and not pkg:is_installed() and not pkg:is_installing() then
				started(tool)
				pkg:install({ version = version ~= "" and version or nil }, vim.schedule_wrap(function(success)
					ended(tool, success)
				end))
			elseif not found and not refreshed then
				no_list = true
			end
		end
		-- The first start without a connection: nothing to look names up in.
		if no_list then
			started(LIST)
			ended(LIST, false)
		elseif refreshed and failed_before(LIST) then
			notice.forget("install-failed:" .. LIST)
		end
		if #unknown > 0 then
			vim.notify("Mason does not know the language server " .. table.concat(unknown, ", ")
				.. " (ensure_installed in nvim-lspconfig's opts).", vim.log.levels.WARN, { title = "NoetherVim" })
		end
	end))
end

---@param package string
---@return boolean
function M.installing(package)
	local ok, registry = pcall(require, "mason-registry")
	if not ok then return false end
	local found, pkg = pcall(registry.get_package, package)
	return found and pkg:is_installing()
end

--- Whether the last try to install it failed, or nothing could be looked up.
---@param package string
---@return boolean
function M.failed(package)
	return failed_before(package) or failed_before(LIST)
end

--- Install what the bundles need before it is first used. A formatter or a
--- debugger is named in the opts of a plugin that loads when you first format
--- or debug, which is a bad moment to begin a download. So the plugins that
--- take such a list (`mason_install` in their `opts_extend`) are loaded once
--- for each set of enabled bundles, until all they name is there.
function M.ahead()
	if vim.g.noethervim_auto_install == false or #vim.api.nvim_list_uis() == 0 then return end
	local enabled = vim.tbl_keys(require("noethervim.catalog.meta").enabled())
	table.sort(enabled)
	local key = "tools-installed:" .. vim.fn.sha256(table.concat(enabled, " ")):sub(1, 12)
	if notice.seen(key) then return end
	local names = {}
	for name, plugin in pairs(require("lazy.core.config").plugins) do
		if vim.tbl_contains(plugin.opts_extend or {}, "mason_install") and plugin._.installed then names[#names + 1] = name end
	end
	require("lazy.core.loader").load(names, { cmd = "NoetherVim tools" })
	require("mason-registry").refresh(vim.schedule_wrap(function()
		local registry = require("mason-registry")
		for tool in pairs(M.asked) do
			if registry.has_package(tool) and not registry.is_installed(tool) then return end
		end
		notice.mark(key)
	end))
end

return M
