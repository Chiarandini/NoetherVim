---@bundle test
---@desc run tests, with the results beside the code (needs a language bundle)
---@companion languages
---@about The neotest framework, with results shown beside the code they
---       cover. The runner itself is language-agnostic; each language
---       bundle registers its own adapter when this bundle is also enabled.
---@requires none
-- NoetherVim bundle: Test Runner
-- Enable with: { import = "noethervim.bundles.tools.test" }
--
-- Provides neotest -- a test runner framework.
--
-- Adapters live with their language, and activate only when both that
-- bundle and this one are enabled (lazy.nvim `optional = true`):
--   • languages/python.lua:  pytest, unittest, Django, via neotest-python
--   • languages/go.lua:      go test, via neotest-golang
--   • languages/rust.lua:    cargo nextest, via neotest-rust
--   • languages/c-cpp.lua:   CTest, via neotest-ctest
--   • languages/java.lua:    JUnit, via neotest-java
--   • languages/web-dev.lua: Jest and Vitest
--
-- Enabling this bundle on its own gives you the UI and no adapters, so
-- `:Neotest run` finds nothing. That is the same arrangement debug.lua
-- uses, and for the same reason: an adapter is only useful to someone who
-- already opted into the language.
--
-- To add an adapter for a language with no bundle, append to `adapters` from
-- lua/plugins/, using the function form of `opts` so the `require` runs
-- at load time rather than while specs are collected:
--
--   { "nvim-neotest/neotest",
--     dependencies = { "some/neotest-adapter" },
--     opts = function(_, opts)
--       table.insert(opts.adapters, require("neotest-adapter")({}))
--     end }

--- Run `fn(neotest)`, after saving and unless something known is in the way:
--- a language bundle that is off, an environment not made yet. neotest would
--- answer "No tests found", which names the file and never the reason.
---@param fn fun(neotest: table, file: string)
---@param kind? "all"|"debug"  one test, or one file's, by default
local function test(fn, kind)
	local debug = kind == "debug"
	return function()
		local run = require("noethervim.run")
		local language = require("noethervim.language")
		local why = language.ready("test") or (debug and language.ready("debug")) or run.save(vim.api.nvim_get_current_buf())
		if why then return vim.notify(require("noethervim.util").shown(why), vim.log.levels.WARN) end
		local file, ctx = vim.api.nvim_buf_get_name(0), run.context(0)
		local lang = ctx and language.get(ctx.ft)
		--- Run them all as a command, with its output below.
		local function launch(plan)
			run.launch(vim.tbl_extend("force", plan, { kind = "project", ft = ctx.ft, root = plan.cwd, focus = false,
				busy = plan.says or "testing", name = "Tests of " .. vim.fs.basename(plan.cwd) }))
		end
		local own = ctx and lang and lang.tests_command and lang.tests_command(ctx)
		if own and kind == "all" then return launch(own) end
		if own then
			return vim.notify(require("noethervim.util").shown(require("noethervim.lib.shared.tests").only_all(own, debug)),
				vim.log.levels.WARN, { title = "Tests" })
		end
		--- A first run reads the project's files before it starts any test.
		local function go()
			if debug then return fn(require("neotest"), file) end
			local done = require("noethervim.statusline.busy").start("testing")
			require("nio").run(function() fn(require("neotest"), file) end, function(ok, err)
				done()
				if not ok then error(err) end
			end)
		end
		if not (ctx and lang and lang.plain_tests) then return go() end
		-- Tests with nothing in the source that marks them: all of them run,
		-- and the output says which failed.
		lang.plain_tests(ctx, function(plan)
			if not plan then return go() end
			if plan.error or debug then
				return vim.notify(require("noethervim.util").shown(plan.error
					or "These tests are plain programs. Press `<F5>` in the source of one to debug it."), vim.log.levels.WARN, { title = "Tests" })
			end
			launch(plan)
		end)
	end
end

--- The directory whose tests <leader>ta runs: the file's project or workspace, or the
--- working directory outside one.
---@param file string
local function project_of(file)
	return require("noethervim.project").top(file, vim.bo.filetype) or vim.uv.cwd()
end

local CODE = vim.tbl_filter(function(ft) return not vim.tbl_contains({ "html", "cmake", "gomod" }, ft) end,
	vim.tbl_keys(require("noethervim.language").files()))
table.sort(CODE)

return {
	{
		"nvim-neotest/neotest",
		dependencies = {
			"nvim-neotest/nvim-nio",
			"nvim-lua/plenary.nvim",
			"antoinemadec/FixCursorHold.nvim",
			"nvim-treesitter/nvim-treesitter",
		},
		cmd    = { "Neotest" },

		config = function(_, opts)
			opts.consumers = opts.consumers or {}
			opts.consumers.noethervim = require("noethervim.lib.test.results").consumer
			require("noethervim.lib.test.parsers").setup()
			require("neotest").setup(opts)
		end,

		-- ── Why <Leader>t ─────────────────────────────────────────────────
		-- Sibling of <Leader>d, the debug namespace. Test and debug are the
		-- two "run my code" bundles, and neotest's dap strategy joins them at
		-- <Leader>td, so adjacent prefixes are the honest shape. <Leader>t
		-- and <Leader>T were both free.
		--
		-- No function keys. The debug bundle owns that tier (F5/F10/F11 and
		-- friends) for its stepping loop, where a key is pressed dozens of
		-- times per session. Testing is run-look-fix, not a loop, and two
		-- bundles reaching for the same six keys is a clash a user cannot
		-- resolve per bundle.
		--
		-- SearchLeader+t is the one key outside: SearchLeader is for pickers,
		-- and neotest has none, so lib/test/find.lua makes one.
		specs = { { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({ { "<leader>t", icon = { icon = require("noethervim.util").icons.checkmark, color = "green" }, group = "Test" } }) },
			{ "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("neotest", {
			{ "<leader>tt", test(function(neotest) neotest.run.run() end),                      desc = "run nearest [t]est" },
			{ "<leader>tf", test(function(neotest, file) neotest.run.run(file) end),            desc = "run test [f]ile" },
			{ "<leader>ta", test(function(neotest, file) neotest.run.run(project_of(file)) end, "all"), desc = "run [a]ll the project's tests" },
			{ "<leader>tl", function() require("neotest").run.run_last() end,                   desc = "run [l]ast test" },
			{ "<leader>tq", function() require("neotest").run.stop() end,                       desc = "[q]uit running test" },
			{ "<leader>ts", function() require("neotest").summary.toggle() end,                 desc = "toggle [s]ummary" },
			{ "<leader>to", function() require("neotest").noethervim.output() end,              desc = "show test [o]utput" },
			{ "<leader>tO", function() require("neotest").output_panel.toggle() end,            desc = "toggle [O]utput panel" },
			{ "<leader>tg", function() require("noethervim.lib.test.find").go() end,            desc = "[g]o to this file's tests, or back" },
			-- In code only: in prose the same key finds a heading, which is
			-- what one looks for there.
			{ require("noethervim.util").search_leader .. "t", function() require("neotest").noethervim.find() end,
			  ft = CODE, desc = "[t]ests" },
			{ "<leader>tw", test(function(neotest, file) neotest.watch.toggle(file) end),       desc = "toggle [w]atch on file" },
		}, {
			-- ── Clicking a glyph ──────────────────────────────────────────
			-- The status consumer marks every test's line in the sign column,
			-- and a sign has no click callback of its own; gutter.lua owns
			-- the 'statuscolumn' click region that lends it one.
			--
			-- The action follows the glyph. A result glyph has something to
			-- show, so it shows it; a glyph for a test that has not run yet has
			-- nothing to show, so it runs it. Left button only, so the right
			-- click keeps the context menu from lua/noethervim/keymaps.lua and
			-- the middle click keeps whatever the terminal does with it.
			gutter = { ["^neotest_"] = function(ctx)
				if ctx.button ~= "l" then return end
				vim.api.nvim_set_current_win(ctx.win)
				vim.api.nvim_win_set_cursor(ctx.win, { ctx.line, 0 })
				local neotest = require("neotest")
				if ctx.sign == "neotest_running" then
					neotest.run.stop()
				elseif ctx.sign == "neotest_test" or ctx.sign == "neotest_namespace" then
					neotest.run.run()
				else
					neotest.noethervim.output()
				end
			end },
		}) } },

		-- `adapters` is built by other bundles, so it needs both halves of
		-- lazy.nvim's list handling:
		--
		-- `opts_extend` makes the merge additive. Without it, `adapters = {}`
		-- below REPLACES whatever the language bundles registered, but only
		-- when this fragment merges after theirs -- and the stock init.lua
		-- imports languages/ before tools/, so that is the normal order.
		-- The symptom is an empty adapter list with nothing to point at.
		--
		-- Each contributor still has to use the function form of `opts`,
		-- because an adapter is an object the adapter plugin constructs. A
		-- table value would be evaluated while specs are still being
		-- collected, before that plugin is on the runtimepath.
		opts_extend = { "adapters" },
		opts = { adapters = {} },
	},

	-- ── Debug the test under the cursor ───────────────────────────────────
	-- Gated on nvim-dap the same way the language adapters are, so the key
	-- only exists when tools/debug.lua is also enabled. Bound here rather
	-- than in the debug bundle because it is a test action that happens to
	-- use a debug strategy, and it sits with its siblings under <Leader>t.
	{
		"mfussenegger/nvim-dap",
		optional = true,
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("nvim-dap", {
			{ "<leader>td", test(function(neotest) neotest.run.run({ strategy = "dap" }) end, "debug"),
			  desc = "[d]ebug nearest test" },
		}) } },
	},
}
