---@bundle python
---@desc Python: the project's environment for running, tests, debugging and the server
---@about Running, tests, the debugger and the language server all use the
---       project's own environment: .venv, uv, poetry, pipenv or conda.
---       :VenvSelect switches to another one, for all of them at once, and is
---       remembered per project. With the test bundle it runs pytest,
---       unittest and Django tests, and with the debug bundle it debugs
---       with debugpy.
---@requires exe=python3 label="Python 3" ft=python
---          why="virtual-environment discovery"
---          install="https://www.python.org/downloads/"
---@requires note="pytest"
---          why="running Python tests, when the test bundle is also enabled"
---          install="pip install pytest, into the environment you test"
---          optional=true
---@recommended ft=python
-- NoetherVim bundle: Python
-- Enable with: { import = "noethervim.bundles.languages.python" }
--
-- Provides venv-selector.nvim -- virtual environment switching.
--   :VenvSelect  pick a venv (.venv, venv, conda, poetry, etc.); the last
--                selection is remembered and reactivated per project
--
-- Automatically reconfigures the LSP (pyright/basedpyright) to use the
-- selected environment and sets VIRTUAL_ENV for terminal commands.
--
-- Also registers the DAP and neotest adapters, but only when tools/debug.lua
-- and tools/test.lua are enabled too -- see the `optional = true` fragments
-- below.

return {
	{
		"linux-cultist/venv-selector.nvim",
		dependencies = { "neovim/nvim-lspconfig" },
		cmd = { "VenvSelect" },
		ft = "python",
		-- The environment in use, named in the statusline; `no venv` while
		-- imports are missing for want of one. The module loads on the first
		-- draw in a Python buffer.
		specs = { { "NoetherVim", optional = true, opts = { segments = {
			["python.env"] = {
				place    = { side = "right" },
				cond     = function(ctx) return vim.bo[ctx.buf].filetype == "python" end,
				provider = function(ctx) return require("noethervim.lib.python.env").segment(ctx) end,
				click    = function(ctx) require("noethervim.lib.python.env").explain(ctx) end,
			},
		}, interpreters = {
			python = function(path) return require("noethervim.lib.python.env").picked(path) end,
		} } } },
		opts = {
			-- Added to the plugin's own searches, which know ~/.virtualenvs
			-- but not ~/.venvs. Written the way its macOS and Linux ones are.
			search = {
				venvs = {
					command = "$FD '/bin/python$' ~/.venvs --no-ignore-vcs --full-path --color never",
				},
			},
		},
	},

	{ "nvim-treesitter/nvim-treesitter",
		opts = { ensure_installed = { "python", "toml" } },
	},

	-- basedpyright and ruff are in core's `ensure_installed`, so the language
	-- server half is already covered, and ruff is the formatter as well. A
	-- project that configures black gets black.
	{ "stevearc/conform.nvim",
		opts = function(_, opts)
			opts.formatters_by_ft = opts.formatters_by_ft or {}
			opts.formatters_by_ft.python = { "ruff_format" }
			opts.by_project = opts.by_project or {}
			opts.by_project.python = { list = { "ruff_format" }, pick = function(buf)
				return require("noethervim.lib.python.format").formatters(buf)
			end }
		end,
	},

	-- ── Python debug adapter ──────────────────────────────────────────────
	-- `optional = true` means lazy.nvim drops this whole fragment unless
	-- nvim-dap is required by something else, i.e. unless tools/debug.lua is
	-- enabled. Enabling this bundle alone installs no debugger.
	--
	-- Two interpreters are in play and they are not the same one. The argument
	-- to setup() is the interpreter that RUNS THE ADAPTER, and it must be able
	-- to `import debugpy`; the one your program runs under is the project's,
	-- the same as <Leader>rf uses (noethervim.lib.python.debug).
	--
	-- Calling setup() with no argument points the adapter at `python3` from
	-- PATH, which on a normal machine cannot import debugpy: Mason installs it
	-- into its own venv. The result is a registered adapter, an installed
	-- package, and a debugger that never starts. Point it at the venv Mason
	-- actually filled, and fall back to `python3` for someone who installed
	-- debugpy themselves.
	{
		"mfussenegger/nvim-dap",
		optional = true,
		dependencies = {
			{
				"mfussenegger/nvim-dap-python",
				ft = "python",
				config = function(_, opts)
					local mason_python = vim.fs.joinpath(vim.fn.stdpath("data"),
						"mason", "packages", "debugpy", "venv", "bin", "python")
					local function setup()
						require("dap-python").setup(
							vim.uv.fs_stat(mason_python) and mason_python or "python3",
							vim.tbl_extend("keep", opts or {}, { include_configs = false }))
					end
					setup()
					-- On a first start it arrives after this.
					local ok, registry = pcall(require, "mason-registry")
					if ok and not vim.uv.fs_stat(mason_python) then
						registry:on("package:install:success", vim.schedule_wrap(function(pkg)
							if pkg.name == "debugpy" then setup() end
						end))
					end
					require("noethervim.lib.python.debug").setup()
				end,
			},
		},
		-- Mason's debugpy is a standalone copy, which is the right one for the
		-- adapter process itself.
		opts = function(_, opts)
			opts.mason_install = opts.mason_install or {}
			table.insert(opts.mason_install, "debugpy")
		end,
	},

	-- ── Python test adapter ───────────────────────────────────────────────
	-- Same `optional = true` gating against tools/test.lua.
	--
	-- Built in an `opts` function so the `require` runs after the adapter
	-- plugin loads; see tools/test.lua for why `adapters` merges as it does.
	--
	-- The interpreter is a function, asked for every run: neotest-python's
	-- own search stops at the first answer, so an environment made or picked
	-- later would need a restart.
	{
		"nvim-neotest/neotest",
		optional = true,
		dependencies = { "nvim-neotest/neotest-python" },
		opts = function(_, opts)
			opts.adapters = opts.adapters or {}
			local adapter = require("neotest-python")({
				python = function(root) return require("noethervim.lib.python.env").command(root) end,
				is_test_file = function(path) return require("noethervim.languages.python.project").is_test_file(path) end,
			})
			-- manage.py says which settings, and the plugin does not go through it.
			local build_spec = adapter.build_spec
			adapter.build_spec = function(args)
				local spec = build_spec(args)
				local dir, settings = require("noethervim.languages.python.project").django(args.tree:data().path)
				if spec and dir and settings then
					spec.env = vim.tbl_extend("keep", spec.env or {}, { DJANGO_SETTINGS_MODULE = settings })
					if type(spec.strategy) == "table" then
						spec.strategy.env = vim.tbl_extend("keep", spec.strategy.env or {}, spec.env)
					end
				end
				return spec
			end
			-- In a uv workspace "all the tests" are those of every package.
			local root = adapter.root
			adapter.root = function(dir) return require("noethervim.languages.python.project").top(dir) or root(dir) end
			table.insert(opts.adapters, adapter)
		end,
	},
}
