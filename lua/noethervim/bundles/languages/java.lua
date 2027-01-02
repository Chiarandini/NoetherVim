---@bundle java
---@desc Java: the jdtls language server, JUnit tests, debugging
---@recommended ft=java
---@about Errors as you type, completion and refactorings from jdtls, the
---       language server Eclipse uses, which it installs for you. With the
---       test bundle it runs JUnit tests in Maven and Gradle projects, and
---       with the debug bundle it stops at breakpoints in programs and tests.
---@requires exe=java label="a JDK 25 or newer" ft=java
---          why="jdtls 1.63 and later run on 25; the project it indexes may target older"
---          install="https://adoptium.net/"
---@requires note="Maven or Gradle"
---          why="neotest-java builds and runs through the project's own tool,
---               when the test bundle is also enabled"
---          install="whichever your project already uses" optional=true
-- NoetherVim bundle: Java
-- Enable with: { import = "noethervim.bundles.languages.java" }
--
-- Provides nvim-jdtls: Java LSP support beyond what plain lspconfig can do.
-- jdtls needs a per-project workspace directory and, for debugging, extra jars
-- loaded into the server itself, neither of which `vim.lsp.enable` expresses.
--
-- nvim-jdtls does NOT start the server on its own; it exposes
-- `require("jdtls").start_or_attach(config)` and expects the config to call it
-- per Java buffer. That call lives in this bundle's `config` below.
--
-- Override settings in lua/plugins/:
--   { "mfussenegger/nvim-jdtls", opts = { settings = { java = { ... } } } }

--- Build the jdtls client config for the current buffer.
---
--- The workspace directory is per project and must not be shared: jdtls stores
--- an index there, and pointing two projects at one directory corrupts it. So
--- its name carries a hash of the root: `app` is a common name for one.
---@param exe string the jdtls to start
---@return table
local function jdtls_config(exe)
	local mason = vim.fs.joinpath(vim.fn.stdpath("data"), "mason")
	local root = require("noethervim.languages.java.project").workspace(vim.api.nvim_buf_get_name(0)) or vim.fn.getcwd()

	-- The debug and test jars are loaded by the server, not by nvim-dap, so
	-- they are passed through `init_options.bundles`. `vim.fn.glob` returns an
	-- empty string when nothing matches, which would otherwise put a bogus ""
	-- entry in the list and make jdtls reject the whole set.
	local bundles = {}
	for _, pattern in ipairs({
		vim.fs.joinpath(mason, "packages", "java-debug-adapter", "extension", "server",
			"com.microsoft.java.debug.plugin-*.jar"),
		vim.fs.joinpath(mason, "packages", "java-test", "extension", "server", "*.jar"),
	}) do
		for _, jar in ipairs(vim.fn.glob(pattern, true, true)) do
			-- Two of java-test's files are no plug-ins for the server, which
			-- reports the whole set as failed over them.
			if jar ~= "" and not jar:find("runner-jar-with-dependencies", 1, true) and not jar:find("jacocoagent", 1, true) then
				bundles[#bundles + 1] = jar
			end
		end
	end

	return {
		-- Eclipse's own project files (.project, .classpath, .settings) go to
		-- the workspace directory, not into the project.
		cmd = { exe, "--jvm-arg=-Djava.import.generatesMetadataFilesAtProjectRoot=false",
			"-data", vim.fs.joinpath(vim.fn.stdpath("cache"), "jdtls",
			vim.fs.basename(root) .. "-" .. vim.fn.sha256(root):sub(1, 8)) },
		root_dir = root,
		init_options = { bundles = bundles },
		-- Classes of the JDK's own insides, which completion put before the
		-- libraries' of the same name.
		settings = { java = { completion = { filteredTypes = {
			"com.sun.*", "sun.*", "jdk.*", "java.awt.List", "org.graalvm.*", "io.micrometer.shaded.*" } } } },
	}
end

return {
	{
		"mfussenegger/nvim-jdtls",
		ft = "java",
		config = function(_, opts)
			local server, warned = require("noethervim.lib.java.server"), false
			local function start(bufnr)
				-- Not Neovim's own nameless buffer, in which it looks up a
				-- filetype's options.
				if vim.bo[bufnr].filetype ~= "java" or vim.api.nvim_buf_get_name(bufnr) == "" then return end
				if vim.fn.executable("java") ~= 1 then return end
				-- jdtls's launcher accepts an older Java and then never comes up,
				-- with nothing on screen to say why. Not a refusal: a jdtls pinned
				-- to an older release still runs there.
				if not warned then
					warned = true
					local java = require("noethervim.lib.java")
					java.major(function(major)
						if not major or major >= java.MIN then return end
						vim.notify(("jdtls needs Java %d or newer and finds Java %d, so the Java language server may not start: %s.")
							:format(java.MIN, major, java.REMEDY), vim.log.levels.WARN)
					end)
				end
				local exe = server.exe()
				if not exe and not (opts and opts.cmd) then return server.install() end
				local config = vim.tbl_deep_extend("force", jdtls_config(exe or "jdtls"), opts or {})

				-- nvim-jdtls registers no debug adapter by itself, the same way it
				-- starts no client by itself.
				local on_attach = config.on_attach
				config.on_attach = function(...)
					if on_attach then on_attach(...) end
					-- Without the debug jars there is nothing to set up.
					if #config.init_options.bundles == 0 or not pcall(require, "dap") then return end
					require("noethervim.lib.java.debug").setup()
				end

				server.watch(config)
				require("jdtls").start_or_attach(config, nil, { bufnr = bufnr })
			end

			-- The debugger's jars too, and now: the server reads them only when
			-- it starts.
			if require("lazy.core.config").plugins["nvim-dap"] then
				require("noethervim.util.mason_install").ensure({ "java-debug-adapter", "java-test" })
			end
			server.read_once()
			server.on_install(function()
				for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_loaded(bufnr) then vim.api.nvim_buf_call(bufnr, function() start(bufnr) end) end
				end
			end)

			-- Both halves are needed. `ft = "java"` means lazy loads this on the
			-- first Java buffer and re-fires FileType for it, but an autocmd
			-- registered here would still miss that buffer on some paths, so
			-- start it directly as well; the autocmd covers every later one.
			vim.api.nvim_create_autocmd("FileType", {
				group = vim.api.nvim_create_augroup("noethervim_jdtls", { clear = true }),
				pattern = "java",
				callback = function(ev) start(ev.buf) end,
			})
			start(vim.api.nvim_get_current_buf())
		end,
	},

	{ "nvim-treesitter/nvim-treesitter",
		opts = { ensure_installed = { "java" } },
	},

	{ "stevearc/conform.nvim",
		opts = function(_, opts)
			opts.formatters_by_ft = opts.formatters_by_ft or {}
			opts.formatters_by_ft.java = { "google-java-format" }
			opts.mason_install = opts.mason_install or {}
			table.insert(opts.mason_install, "google-java-format")
		end,
	},

	-- ── Java debug adapter ────────────────────────────────────────────────
	-- `optional = true` gates this on tools/debug.lua, like every other
	-- language bundle.
	--
	-- Java is the one language here whose debug adapter is not a separate
	-- process: java-debug-adapter is a jar loaded into jdtls, which then serves
	-- DAP over the language server. That is why there is no `dap.adapters.java`
	-- to define; asking Mason for the jars is what makes `nvim-jdtls` register
	-- the adapter when it starts. `java-test` carries the JUnit half that
	-- neotest-java drives.
	{
		"mfussenegger/nvim-dap",
		optional = true,
		opts = function(_, opts)
			opts.mason_install = opts.mason_install or {}
			vim.list_extend(opts.mason_install, { "java-debug-adapter", "java-test" })
		end,
	},

	-- ── Java test adapter ─────────────────────────────────────────────────
	-- `optional = true` means lazy.nvim drops this fragment unless neotest is
	-- required by something else, i.e. unless tools/test.lua is enabled.
	--
	-- neotest-java reads the classpath from the running jdtls client, which is
	-- what the config above starts, and detects Maven or Gradle from the
	-- project itself.
	{
		"nvim-neotest/neotest",
		optional = true,
		dependencies = { "rcasia/neotest-java" },
		opts = function(_, opts)
			opts.adapters = opts.adapters or {}
			table.insert(opts.adapters, require("noethervim.lib.java.test").adapter())
		end,
	},
}
