---@bundle rust
---@desc Rust: rust-analyzer in full, tests, debugging, macro expansion
---@about rustaceanvim goes past plain rust-analyzer with macro expansion,
---       runnables and debuggables, the crate graph, hover actions and
---       structural search-replace. It manages its own LSP client, so no
---       lspconfig entry is needed. With the test bundle also enabled, cargo
---       tests run through neotest; with the debug bundle, it loads debug
---       targets from rust-analyzer once an adapter is installed.
---@requires exe=rust-analyzer label="rust-analyzer" ft=rust
---          why="every rustaceanvim feature"
---          install="rustup component add rust-analyzer"
---@requires exe=cargo label="Cargo" ft=rust
---          why="building and running from the editor"
---          install="https://rustup.rs/"
---@requires exe=cargo-nextest label="cargo-nextest"
---          why="running tests, when the test bundle is also enabled;
---               neotest-rust drives nextest rather than cargo test"
---          install="cargo install cargo-nextest" optional=true
---@requires exe=codelldb label="codelldb"
---          why="stepping through Rust, when the debug bundle is also enabled"
---          install=":MasonInstall codelldb, or put lldb-dap on PATH" optional=true
---@recommended ft=rust
-- NoetherVim bundle: Rust
-- Enable with: { import = "noethervim.bundles.languages.rust" }
--
-- Provides rustaceanvim: enhanced Rust development beyond plain rust-analyzer.
--   Macro expansion, runnables/debuggables, crate graph, hover actions,
--   structural search-replace, join lines, and more.
--
-- Commands:
--   :RustLsp runnables       run a target (binary, test, doctest)
--   :RustLsp testables       run tests; reports into neotest when that
--                            bundle is enabled, a terminal otherwise
--   :RustLsp debuggables     debug a target (needs the debug bundle)
--   :RustLsp expandMacro     expand the macro under the cursor
--   :RustLsp explainError    rustc --explain for the error under the cursor
--   :RustLsp openCargo       open the current package's Cargo.toml
--   :RustLsp openDocs        docs.rs for the symbol under the cursor
--   :RustLsp parentModule    jump to the parent module
--   :RustLsp ssr             structural search and replace
--   :RustLsp crateGraph      render the crate graph (needs graphviz)
--   :RustAnalyzer restart    restart the language server
--   `:help rustaceanvim` lists the rest.
--
-- :RustLsp is created when rust-analyzer finishes initializing and removed
-- when it exits, so on a cold crate it does not exist for the first seconds
-- after opening a buffer; until then it reports E492. :RustAnalyzer is
-- available as soon as a Rust buffer opens.
--
-- rustaceanvim manages its own LSP client, so there is no lspconfig setup for
-- rust-analyzer here. Just make sure rust-analyzer is installed.
--
-- Override settings in lua/plugins/, through the plugin's opts, as with any
-- plugin; they merge with these:
--   { "mrcjkb/rustaceanvim", opts = { server = { default_settings = { ... } } } }
--
-- <F5> builds and debugs the program <Leader>rf runs, through codelldb.

return {
	{
		"mrcjkb/rustaceanvim",
		version = "^9",

		-- rustaceanvim has no setup(): it reads `vim.g.rustaceanvim` when its
		-- config module is first required, and takes a function there. The
		-- global returns this spec's opts merged with yours, so opts work as
		-- they do on any plugin. A `vim.g.rustaceanvim` of your own, set above
		-- lazy.setup(), replaces it instead. `config` is empty so lazy does not
		-- call the setup() rustaceanvim lacks.
		specs = { { "NoetherVim", optional = true, opts = { g = {
			rustaceanvim = require("noethervim.util").opts_of("rustaceanvim"),
		}, startup = {
			-- rustup puts a `rust-analyzer` on PATH even without the component,
			-- so the server fails to start and nothing looks missing.
			["rust.analyzer"] = function()
				vim.api.nvim_create_autocmd("FileType", { pattern = "rust", once = true, callback = function()
					-- Nothing on PATH at all: the bundle's own notice says it.
					if vim.fn.executable("rust-analyzer") ~= 1 then return end
					local analyzer = require("noethervim.languages.rust.analyzer")
					analyzer.runs(function(fine)
						if not fine then vim.notify(require("noethervim.util").shown(analyzer.MISSING), vim.log.levels.WARN) end
					end)
				end })
			end,
		} } } },
		config = function() end,
		opts = {
			-- Off: it builds every target when a file opens and lists what it
			-- built, so <F5> after an edit debugged the program from before it.
			-- The entry below builds first. :RustLsp debuggables still offers
			-- every target.
			dap = { autoload_configurations = false },
			server = {
				-- A .rs file in no project gets a server of its own: see
				-- lib/rust/loose.lua. The conditions are rustaceanvim's.
				auto_attach = function(buf)
					if vim.bo[buf].buftype ~= "" or not vim.uv.fs_stat(vim.api.nvim_buf_get_name(buf))
						or vim.fn.executable("rust-analyzer") ~= 1 then return false end
					return require("noethervim.lib.rust.loose").attach(buf)
				end,
			},
		},

		-- Upstream's own guidance ("this plugin is already lazy"): rustaceanvim
		-- does all its work from ftplugin files, so loading it is little more
		-- than a runtimepath entry. `ft = "rust"` looks tighter but costs the
		-- Cargo.toml half, since rustaceanvim also ships an ftplugin/toml.lua
		-- that reloads the workspace when you save a manifest; under `ft` that
		-- file never runs unless a Rust buffer opened first.
		lazy = false,
	},

	-- Treesitter is the exception to the list-replacement rule: core declares
	-- `opts_extend = { "ensure_installed" }`, so this appends. `toml` comes
	-- along for Cargo.toml, which is as much a Rust file as anything here.
	{ "nvim-treesitter/nvim-treesitter",
		opts = { ensure_installed = { "rust", "toml" } },
	},

	-- rustfmt arrives with the toolchain rather than from Mason, so this
	-- claims the filetype without adding an install.
	{ "stevearc/conform.nvim",
		opts = function(_, opts)
			opts.formatters_by_ft = opts.formatters_by_ft or {}
			opts.formatters_by_ft.rust = { "rustfmt" }
		end,
	},

	-- ── Rust debug adapter ────────────────────────────────────────────────
	-- `optional = true` gates this on tools/debug.lua, like every other
	-- language bundle.
	--
	-- The adapter is registered here rather than left to rustaceanvim, which
	-- does register it but only as a side effect of building a debug
	-- configuration, about a second and a half after rust-analyzer attaches.
	-- Whatever reaches nvim-dap before then finds nothing: neotest's dap
	-- strategy names the adapter directly instead of going through
	-- rustaceanvim, so <Leader>td in the first moments of a buffer answered
	-- "config references missing adapter codelldb". Defining it up front makes
	-- the adapter's existence independent of that timing.
	--
	-- Same shape as languages/c-cpp.lua, and resolved the same way: Mason
	-- prepends its bin directory to PATH, so the package name is enough.
	-- Guarded on nil in both directions -- c-cpp may have defined it already,
	-- and rustaceanvim's own registration is guarded too, so it defers here.
	{
		"mfussenegger/nvim-dap",
		optional = true,
		opts = function(_, opts)
			opts.mason_install = opts.mason_install or {}
			table.insert(opts.mason_install, "codelldb")

			local dap = require("dap")
			require("noethervim.lib.shared.debug").codelldb(dap)
			dap.configurations.rust = vim.list_extend(dap.configurations.rust or {}, {
				require("noethervim.lib.shared.debug").program(dap, { name = "This program", type = "codelldb",
					sourceLanguages = { "rust" } }),
			})
		end,
	},

	-- ── Rust test adapter ─────────────────────────────────────────────────
	-- `optional = true` means lazy.nvim drops this fragment unless neotest is
	-- required by something else, i.e. unless tools/test.lua is enabled.
	--
	-- neotest-rust owns the adapter rather than the one bundled with
	-- rustaceanvim, because rustaceanvim's result parsing is wrong in both of
	-- its modes: scraping `cargo test` stdout attributes the process exit code
	-- to every discovered test, so one failure marks the whole run red, and the
	-- nextest path looks for `</failure>` while nextest emits a self-closing
	-- `<failure ... />`. Measured on a crate with one passing and one failing
	-- test: rustaceanvim reports 0 passed / 2 failed, neotest-rust reports
	-- 1 and 1, which is what `cargo test` says.
	--
	-- Requiring `rustaceanvim.neotest` anyway is deliberate and is not dead
	-- code. `:RustLsp testables` picks its executor by asking whether that
	-- module is in `package.loaded`; when it is, the command resolves a neotest
	-- position id and calls `neotest.run.run(id)` rather than opening a
	-- terminal. Both build the same `<file>::<module>::<test>` id, so the
	-- command keeps reporting into neotest while neotest-rust produces the
	-- results.
	--
	-- Built in an `opts` function so the requires run after the plugins load;
	-- see tools/test.lua for why `adapters` merges as it does.
	{
		"nvim-neotest/neotest",
		optional = true,
		dependencies = { "mrcjkb/rustaceanvim", "rouge8/neotest-rust" },
		opts = function(_, opts)
			pcall(require, "rustaceanvim.neotest")
			opts.adapters = opts.adapters or {}

			local rust = require("neotest-rust")

			-- neotest-rust memoises `cargo metadata` per directory. `root(dir)`
			-- caches under the directory it was handed; `filter_dir` later asks
			-- for the workspace root. In a single crate those are the same key
			-- and the second lookup is a hit. In a workspace opened from below
			-- its root they differ, and the miss runs `Job:sync()` from
			-- discovery, which is a fast event context where vim.wait is
			-- illegal (E5560). Discovery aborts, no positions are ever found,
			-- and every buffer answers "No tests found" with nothing wrong with
			-- the file.
			--
			-- Warming the cache under the root it just returned is enough, and
			-- needs only the adapter's own entry point: `root()` of a workspace
			-- root memoises under that root. Both calls happen where neotest
			-- resolves adapters, which is not a fast context; the one that
			-- cannot afford a subprocess is the later one, and it now hits.
			--
			-- Both calls get a minute instead of plenary's five seconds.
			-- `Job:sync()` raises when `cargo metadata` takes longer, root()
			-- lets the error out, and neotest then starts with no adapter: the
			-- same "No tests found", on a busy machine (the weekly capability
			-- run hit it twice from a workspace member). Only these calls wait
			-- longer, and only while they run.
			--
			-- Where Cargo answers with an error there are no tests to find, and
			-- neotest-rust must not ask: it decodes the empty answer, its job
			-- never ends, and the editor waits out the whole minute. Stepping
			-- into the standard library is enough to get there. So Cargo is
			-- asked here first, once for each directory that answers.
			local nio = require("nio")
			local Job = require("plenary.job")
			local answers = {}
			local function cargo_answers(dir)
				if answers[dir] then return true end
				local done = nio.control.future()
				local ok = pcall(vim.system, { "cargo", "metadata", "--no-deps", "--format-version", "1" }, { cwd = dir },
					function(r) done.set(r.code == 0) end)
				answers[dir] = ok and done.wait() or nil
				nio.scheduler()
				return answers[dir] == true
			end
			local function patiently(fn, dir)
				local sync = Job.sync
				Job.sync = function(job, timeout, interval) return sync(job, timeout or 60000, interval) end
				local ok, result = pcall(fn, dir)
				Job.sync = sync
				if not ok then error(result, 0) end
				return result
			end
			local root_of = rust.root
			rust.root = function(dir)
				local manifest = vim.fs.root(dir, "Cargo.toml")
				if not manifest or not cargo_answers(manifest) then return nil end
				local root = patiently(root_of, dir)
				if root and root ~= dir then
					answers[root] = pcall(patiently, root_of, root) or nil
				end
				return root
			end
			-- With no project, neotest walks the working directory and asks this
			-- about each folder in it.
			local filter_dir = rust.filter_dir
			rust.filter_dir = function(name, rel_path, root)
				if not answers[root] then return name ~= "target" end
				return filter_dir(name, rel_path, root)
			end

			-- nextest redraws its progress with escape codes, which wipe the
			-- failed assertion out of the output <Leader>to shows.
			local build_spec = rust.build_spec
			rust.build_spec = function(args)
				local spec = build_spec(args)
				if spec then spec.env = vim.tbl_extend("keep", spec.env or {}, { NEXTEST_SHOW_PROGRESS = "none" }) end
				return spec
			end

			table.insert(opts.adapters, rust)
		end,
	},
}
