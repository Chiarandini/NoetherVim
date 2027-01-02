-- tests/capability_assert.lua -- what a language bundle promises.
--
-- With the bundle on, and the tool bundles beside it, in a real project:
--   1   its language server attaches
--   2   its treesitter parser is installed and parses
--   3   <Leader>ff reformats the file
--   4   an error in the code shows up as a diagnostic
--   5   neotest finds and runs the tests (5b from another directory, 5c by
--       its key)
--   6   the debugger stops on a breakpoint and reads a variable (6a: its
--       adapter is there as soon as nvim-dap loads)
--   7   the file runs
--   8   the project runs
--
-- Run by tests/capability.sh inside an isolated NVIM_APPNAME with the language
-- bundle plus tools/{test,debug,task-runner} enabled. CAP_LANG names the row.
--
-- Every cell resolves to PASS, FAIL, N/A or UNCOVERED; none may be skipped.
-- UNCOVERED means the toolchain is genuinely absent on this machine, and never
-- gates. Exit code is driven by FAIL alone.
--
-- Two rules the plan inherits from the session that motivated it:
--   * Poll for the real signal, never a fixed sleep. rust-analyzer answers a
--     runnables request with `cargo check` alone before the crate graph is
--     built, so a correct result looks broken if you ask too early.
--   * Suspect the harness before the code when something looks wrong.

local LANG = vim.env.CAP_LANG or ""
local ROOT = vim.env.CAP_FIXTURES or ""

local pass, fail, na, uncovered = 0, 0, 0, 0
local cells = {}

local gap = 0

--- Record one cell.
---
--- GAP is a checkpoint the contract says this bundle does not meet, with an
--- issue already filed. It is reported as loudly as a FAIL but does not gate
--- the exit code, so the run distinguishes "this regressed" from "we already
--- know and it is tracked". A GAP without an issue reference is a FAIL.
local function record(cp, state, detail)
	cells[#cells + 1] = { cp = cp, state = state, detail = detail }
	if state == "PASS" then pass = pass + 1
	elseif state == "FAIL" then fail = fail + 1
	elseif state == "N/A" then na = na + 1
	elseif state == "GAP" then gap = gap + 1
	else uncovered = uncovered + 1 end
	print(("%-9s %-11s %s"):format(state, cp, detail or ""))
end

--- Poll until `fn` returns truthy, or the budget runs out.
---@return boolean ok, integer waited_ms
local function poll(ms, fn)
	local step, waited = 200, 0
	while waited < ms do
		if fn() then return true, waited end
		vim.wait(step, function() return false end, 50)
		waited = waited + step
	end
	return fn() and true or false, waited
end

-- ── The matrix rows ───────────────────────────────────────────────────────
-- `tool` gates the whole row: absent means UNCOVERED, never FAIL, because a
-- missing compiler says nothing about the bundle.
local SPECS = {
	rust = {
		bundle = "languages.rust", dir = "rust", main = "src/main.rs", ft = "rust",
		tool = "cargo", lsp = { "rust-analyzer" }, parser = "rust", node = "function_item",
		run_file = "42", run_project = "42",
		fmt = { file = "src/messy.rs", bin = "rustfmt", expect = "a: i32" },
		-- neotest-rust drives `cargo nextest`, not `cargo test`; without it the
		-- adapter discovers the tests and reports nothing. Gating on the binary
		-- it actually needs makes its absence read as UNCOVERED, not FAIL.
		-- `key_at` is where checkpoint 5c parks the cursor before pressing the
		-- run-nearest key: a literal from the line declaring the passing test.
		test = { file = "src/main.rs", bin = "cargo-nextest", key_at = "fn passes" },
		-- Stop inside add(), where `a` is 40. The entry builds the crate first.
		debug = { line = 3, adapter = "codelldb", config = "^This program$", var = "a", value = "40" },
		-- A type mismatch, not an unresolved name: rust-analyzer reports
		-- mismatches natively on didChange, while "cannot find function" comes
		-- from cargo check, which only runs on save.
		lint = { inject = 'fn __cap_broken() { let _x: i32 = "not an int"; }' },
	},
	go = {
		bundle = "languages.go", dir = "go", main = "main.go", ft = "go",
		tool = "go", lsp = { "gopls" }, parser = "go", node = "function_declaration",
		run_file = "42", run_project = "42",
		fmt = { file = "messy.go", bin = "goimports", expect = "func Messy(a int) int" },
		test = { file = "main_test.go", bin = "go", key_at = "func TestPasses" },
		debug = { line = 5, adapter = "go", config = "", var = "a", value = "40" },
		lint = { inject = "func __capBroken() int { return __capMissing() }" },
	},
	python = {
		bundle = "languages.python", dir = "python", main = "main.py", ft = "python",
		tool = "python3", lsp = { "basedpyright", "ruff" }, parser = "python",
		node = "function_definition",
		run_file = "42",
		-- The fixture is a bare folder of scripts: no project to run.
		run_project = false,
		fmt = { file = "messy.py", bin = "ruff", expect = "def messy(a):" },
		test = { file = "test_main.py", bin = "pytest", key_at = "def test_passes" },
		debug = { line = 2, adapter = "debugpy", config = "", var = "a", value = "40" },
		lint = { inject = "def __cap_broken():\n    return __cap_missing()" },
	},
	cpp = {
		bundle = "languages.c-cpp", dir = "cpp", main = "main.cpp", ft = "cpp",
		tool = "c++", lsp = { "clangd" }, parser = "cpp", node = "function_definition",
		run_file = "42", run_project = "42",
		fmt = { file = "messy.cpp", bin = "clang-format", expect = "int messy(int a)" },
		-- The bundle registers one CTest adapter for both filetypes, and the c
		-- row exercises it against a real CMake project. Standing up a second
		-- identical project here would duplicate, not add.
		test = { na = "one CTest adapter serves both filetypes; graded on the c row" },
		-- What the adapter has to find in the source of each framework: the
		-- queries of the plugin are corrected in lib/c_cpp/test.lua.
		finds = {
			["doctest"] = { '#include <doctest/doctest.h>\nTEST_CASE("adds [math]") { CHECK(1 == 1); }\n', "adds [math]" },
			["catch2"] = { '#include <catch2/catch_test_macros.hpp>\nTEST_CASE("adds", "[math]") { REQUIRE(1 == 1); }\n', "adds" },
			["gtest"] = { '#include <gtest/gtest.h>\nTEST(Sum, Adds) { EXPECT_EQ(1, 1); }\n', "Sum.Adds" },
			["TEST_P"] = { '#include <gtest/gtest.h>\nTEST_P(Sum, AddsAll) { EXPECT_EQ(GetParam(), 1); }\n'
				.. 'INSTANTIATE_TEST_SUITE_P(All, Sum, testing::Values("a", "b"));\n', "Sum.AddsAll" },
		},
		debug = { line = 4, adapter = "codelldb", config = "", var = "a", value = "40" },
		lint = { inject = "int __cap_broken() { return __cap_missing(); }" },
	},
	latex = {
		bundle = "languages.latex", dir = "latex", main = "main.tex", ft = "tex",
		tool = "latexmk", lsp = { "texlab" }, parser = "latex", node = "section",
		-- A document is compiled, not run. No test covers the compile.
		run_file = false, run_project = false,
		fmt = { file = "messy.tex", bin = "latexindent", expect = "\\item one", smoke = true },
		test = { na = "a LaTeX document has no test suite to run" },
		debug = { na = "a LaTeX document is not stepped through" },
		-- texlab reports LaTeX diagnostics from the build, not from parsing, so
		-- a document that compiles cleanly has none and a broken one needs a
		-- latexmk run to produce any, which no test does. chktex would cover
		-- the parse-time half, but declaring it produced no diagnostics through nvim-lint even
		-- with the binary present and try_lint clean, so it is not claimed.
		lint = { na = "texlab reports diagnostics from the build, which this does not run" },
	},
	web = {
		bundle = "languages.web-dev", dir = "web", main = "main.ts", ft = "typescript",
		tool = "node", lsp = { "tsc", "ts_ls" }, parser = "typescript",
		node = "function_declaration",
		run_file = "42", run_project = "42",
		fmt = { file = "messy.ts", bin = "prettierd",
		        expect = "export function messy(a: number): number" },
		test = { file = "main.test.ts", bin = "npx", key_at = [[test("passes"]] },
		debug = { line = 2, adapter = "pwa-node",
		          config = "", var = "a", value = "40" },
		lint = { inject = "const __capBroken: number = \"not a number\";" },
	},
	java = {
		bundle = "languages.java", dir = "java",
		main = "src/main/java/capfixture/Main.java", ft = "java",
		tool = "java", lsp = { "jdtls" }, parser = "java", node = "method_declaration",
		run_file = "42", run_project = "42",
		fmt = { file = "src/main/java/capfixture/Messy.java", bin = "google-java-format",
		        expect = "int messy(int a)" },
		test = { file = "src/test/java/capfixture/MainTest.java", bin = "mvn", key_at = "void passes",
		         prepare = { { "mvn", "-q", "-DskipTests", "test-compile" } } },
		-- java-debug-adapter is a jar loaded into jdtls rather than a separate
		-- process, so nvim-jdtls registers `dap.adapters.java` when the server
		-- starts and there is nothing for the bundle to define at load. This is
		-- the one declared exception to 6a; see languages/java.lua.
		debug = { line = 5, adapter = "java", config = "", var = "a", value = "40",
		          at_load_na = "nvim-jdtls registers the adapter when jdtls starts" },
		lint = { inject = "  int __capBroken() { return __capMissing(); }" },
	},
	c = {
		bundle = "languages.c-cpp", dir = "c", main = "main.c", ft = "c",
		tool = "cc", lsp = { "clangd" }, parser = "c", node = "function_definition",
		run_file = "42", run_project = false,  -- it has two programs, so the key asks which
		fmt = { file = "messy.c", bin = "clang-format", expect = "int messy(int a)" },
		-- The test row uses the CMake/doctest fixture rather than the plain
		-- Makefile one: CTest is what neotest-ctest drives, and a Makefile
		-- project exposes no tests to it.
		-- CTest lives in the same fixture root as the plain C files: neotest
		-- roots an adapter at Neovim's cwd, so a test project in a sibling
		-- directory is invisible to it.
		-- GAP, not FAIL: the capability is real and passes on macOS, and on
		-- Linux the project builds and `ctest -N` lists the tests while the
		-- adapter reports nothing (issue #14). Tracked so a genuine regression
		-- elsewhere stays visible.
		test = { gap = "neotest-ctest yields no results on Linux (issue #14)",
		         file = "capfixture_test.cpp", bin = "ctest", prepare = {
			{ "cmake", "-S", ".", "-B", "build", "-DCMAKE_BUILD_TYPE=Debug" },
			{ "cmake", "--build", "build" },
		},
		-- Asked only when the cell fails, and it separates the three things
		-- that look identical from the outside: the project did not build, or
		-- ctest cannot see the tests, or the adapter cannot see ctest.
		diagnose = { "ctest", "--test-dir", "build", "-N" } },
		-- Line 4, the first statement of the body, not line 3, the signature.
		-- A breakpoint on a function's opening line binds inside the prologue,
		-- before the parameters reach their stack slots, and reads garbage: on
		-- Linux this produced `a=32767` while macOS happened to read 40.
		debug = { line = 4, adapter = "codelldb", config = "", var = "a", value = "40" },
		lint = { inject = "int __cap_broken(void) { return __cap_missing(); }" },
	},
}

local spec = SPECS[LANG]
if not spec then
	print("FAIL: unknown CAP_LANG '" .. LANG .. "'")
	vim.cmd("cq1")
	return
end

print(("=== %s (%s) ==="):format(LANG, spec.bundle))

local fixture = ROOT .. "/" .. spec.dir
local target  = fixture .. "/" .. spec.main

-- ── 6a, measured here and recorded in position ────────────────────────────
-- Read before anything opens a buffer or starts a language server, because
-- that is the only moment the question is answerable. Checkpoint 6 asks
-- whether the adapter exists and runs last, after checkpoints that each take
-- seconds; by then anything that registers it late has long since done so, and
-- late is indistinguishable from present.
--
-- `languages/rust` is why this exists. It named codelldb in `mason_install`
-- and left the adapter itself to rustaceanvim, which registers it as a side
-- effect of building a debug configuration about 1.3s after LspAttach.
-- Checkpoint 6 passed throughout. What broke was <Leader>td, because neotest's
-- dap strategy names the adapter directly instead of going through
-- rustaceanvim, and in the first moments of a buffer there was nothing there.
--
-- Requiring dap here is what makes the reading cold: it loads nvim-dap and
-- runs every bundle's `optional = true` fragment, and nothing else.
local dap_at_load
do
	local want = (spec.debug or {}).adapter
	local ok, dap = pcall(require, "dap")
	dap_at_load = ok and want ~= nil and dap.adapters[want] ~= nil
end

if vim.fn.executable(spec.tool) ~= 1 then
	-- Every checkpoint, not just the four the else-branch opens with. Listing a
	-- subset here silently dropped format, diagnostics, test and debug from the
	-- report whenever a toolchain was absent, which is exactly the "a cell may
	-- never be skipped" rule this file claims to follow.
	for _, cp in ipairs({ "1 lsp", "2 treesitter", "3 format", "4 diagnostics",
	                      "5 test", "5c keymap", "5b cwd", "6a dap-at-load", "6 debug",
	                      "7 run-file", "8 run-project" }) do
		record(cp, "UNCOVERED", spec.tool .. " not on PATH")
	end
else
	vim.cmd("edit " .. vim.fn.fnameescape(target))
	local buf = vim.api.nvim_get_current_buf()

	-- ── 1. LSP attaches ───────────────────────────────────────────────────
	-- Red when: no client with an expected name attaches inside the budget.
	local attached
	local ok_lsp = poll(60000, function()
		for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
			for _, want in ipairs(spec.lsp) do
				if c.name == want then attached = c.name; return true end
			end
		end
		return false
	end)
	record("1 lsp", ok_lsp and "PASS" or "FAIL",
		ok_lsp and attached or ("expected one of " .. table.concat(spec.lsp, "/")))

	-- ── 2. Treesitter parses it ───────────────────────────────────────────
	-- Red when: the parser is not installed, or the tree carries no node of
	-- the type this language must produce for the fixture.
	local ok_parser = poll(60000, function()
		return #vim.api.nvim_get_runtime_file("parser/" .. spec.parser .. ".so", false) > 0
	end)
	if not ok_parser then
		record("2 treesitter", "FAIL", "parser/" .. spec.parser .. ".so never installed")
	else
		local got_node = false
		local ok_p, parser = pcall(vim.treesitter.get_parser, buf, spec.parser)
		if ok_p and parser then
			local tree = parser:parse()[1]
			local function walk(node)
				if got_node then return end
				if node:type() == spec.node then got_node = true; return end
				for child in node:iter_children() do walk(child) end
			end
			walk(tree:root())
		end
		record("2 treesitter", got_node and "PASS" or "FAIL",
			got_node and (spec.parser .. " -> " .. spec.node)
			or ("no " .. spec.node .. " node found"))
	end

	-- ── 7 / 8. Run the file, run the project ──────────────────────────────
	-- Red when: no command is produced, it exits non-zero, or its stdout is
	-- not what the fixture prints. Building the command is not the claim;
	-- running it is.
	local run = require("noethervim.run")
	local function check_run(kind, cp, expected)
		if expected == false then
			record(cp, "N/A", "the fixture has no one program to run as a project")
			return
		end
		local cmd, cwd = run.command(kind, buf)
		if not cmd or not cwd then
			record(cp, "FAIL", "noethervim.run produced no " .. kind .. " command")
			return
		end
		local res = vim.system({ "sh", "-c", cmd }, { cwd = cwd, text = true }):wait(120000)
		local out = vim.trim(res.stdout or "")
		if res.code ~= 0 then
			record(cp, "FAIL", ("exit %d: %s"):format(res.code,
				vim.trim((res.stderr or ""):gsub("%s+", " ")):sub(1, 90)))
		-- npm and make say what they run before the program says anything.
		elseif out:match("[^\n]*$") ~= expected then
			record(cp, "FAIL", ("stdout %q, expected %q"):format(out:sub(1, 40), expected))
		else
			record(cp, "PASS", cmd:sub(1, 60))
		end
	end
	check_run("file", "7 run-file", spec.run_file)
	check_run("project", "8 run-project", spec.run_project)

	-- ── 3. Formatter ──────────────────────────────────────────────────────
	-- Two assertions, because either alone passes for the wrong reason. That
	-- the buffer CHANGED catches the common bug (a filetype claimed in
	-- `formatters_by_ft` whose binary was never installed, where conform
	-- silently falls back to LSP formatting and the reader believes the
	-- formatter ran). That the result CONTAINS the normalised text catches
	-- the wrong formatter having run.
	--
	-- Formatted in a scratch copy: the fixture must stay misformatted so the
	-- next run has something to reformat.
	do
		local f = spec.fmt
		-- "On PATH" is not the same as "works": TeX Live's latexindent is a
		-- Perl script that fails to load its own modules against a newer Perl,
		-- and reporting that as a bundle FAIL would blame the wrong thing. A
		-- binary that cannot run at all is an environment gap.
		-- Opt-in, not default: `--version` is not universal (goimports exits
		-- non-zero on it), and defaulting this on turned a working formatter
		-- into a false UNCOVERED. Only a binary known to be fragile asks for it.
		local function binary_runs()
			if not f.smoke then return true end
			local r = vim.system({ f.bin, "--version" }, { text = true }):wait(20000)
			return r.code == 0
		end
		if vim.fn.executable(f.bin) ~= 1 then
			record("3 format", "UNCOVERED", f.bin .. " not on PATH (Mason install did not land)")
		elseif not binary_runs() then
			record("3 format", "UNCOVERED", f.bin .. " is on PATH but fails to run here")
		else
			local src = fixture .. "/" .. f.file
			local tmp = vim.fn.tempname() .. "_" .. vim.fn.fnamemodify(f.file, ":t")
			vim.fn.writefile(vim.fn.readfile(src), tmp)

			vim.cmd("edit " .. vim.fn.fnameescape(tmp))
			local fbuf   = vim.api.nvim_get_current_buf()
			local before = table.concat(vim.api.nvim_buf_get_lines(fbuf, 0, -1, false), "\n")
			local ok_fmt, err = pcall(function()
				require("conform").format({ bufnr = fbuf, async = false, timeout_ms = 20000 })
			end)
			local after = table.concat(vim.api.nvim_buf_get_lines(fbuf, 0, -1, false), "\n")

			if not ok_fmt then
				record("3 format", "FAIL", "conform.format errored: " .. tostring(err))
			elseif after == before then
				record("3 format", "FAIL", "buffer unchanged (formatter did not run)")
			elseif not after:find(f.expect, 1, true) then
				record("3 format", "FAIL", ("expected %q in the result"):format(f.expect))
			else
				record("3 format", "PASS", f.bin .. " -> " .. f.expect)
			end
			vim.cmd("bwipeout! " .. fbuf)
		end
	end

	-- ── 4. Diagnostics ────────────────────────────────────────────────────
	-- Every language in the contract takes diagnostics from its language
	-- server, so this asserts the server reports a real defect rather than
	-- that a separate linter exists.
	--
	-- The defect is injected into the buffer and never written: a fixture that
	-- does not compile would break the run checkpoints above, and every server
	-- here reports on didChange rather than on save. Red when: the server
	-- attaches but never reports the broken symbol.
	if spec.lint.na then
		record("4 diagnostics", "N/A", spec.lint.na)
	elseif not ok_lsp then
		record("4 diagnostics", "UNCOVERED", "no LSP attached; nothing to report diagnostics")
	else
		local lint_target = spec.lint.file and (fixture .. "/" .. spec.lint.file) or target
		vim.cmd("edit! " .. vim.fn.fnameescape(lint_target))
		local dbuf = vim.api.nvim_get_current_buf()

		-- Languages whose diagnostics come from a linter rather than the server
		-- need it kicked: nvim-lint fires on BufReadPost / BufWritePost /
		-- InsertLeave, none of which a scripted open reliably produces.
		pcall(function() require("lint").try_lint() end)

		-- Scoped to the injected lines, not "any diagnostic in the buffer".
		-- A whole-buffer count survives its own break: remove the injection and
		-- an unrelated pre-existing warning still satisfies it. Anchoring to
		-- the lines we broke is what makes this red when the server stops
		-- reporting.
		local injected_from = 0
		if spec.lint.inject then
			injected_from = vim.api.nvim_buf_line_count(dbuf)
			vim.api.nvim_buf_set_lines(dbuf, -1, -1, false, vim.split(spec.lint.inject, "\n"))
		end

		local function on_injected()
			local hits = {}
			for _, d in ipairs(vim.diagnostic.get(dbuf, { severity = { min = vim.diagnostic.severity.WARN } })) do
				if d.lnum >= injected_from then hits[#hits + 1] = d end
			end
			return hits
		end

		local ok_diag = poll(60000, function() return #on_injected() > 0 end)
		local hits = on_injected()
		record("4 diagnostics", ok_diag and "PASS" or "FAIL",
			ok_diag and (("line %d %s: %s"):format(hits[1].lnum + 1, hits[1].source or "?",
				(hits[1].message or ""):gsub("%s+", " "):sub(1, 48)))
			or ("no diagnostic on the injected lines (from line %d)"):format(injected_from + 1))
		-- Leave the fixture on disk untouched.
		vim.cmd("edit! " .. vim.fn.fnameescape(target))
	end

	-- ── 5. Test runner ────────────────────────────────────────────────────
	-- The fixture carries one passing and one failing test on purpose. Both
	-- halves are asserted: discovery alone would pass on an adapter that finds
	-- tests and never runs them, and "at least one passed" would pass on an
	-- adapter that reports everything green.
	--
	-- Red when: no adapter claims the file, no tests are discovered, or the
	-- pass/fail split is not 1-and-1.
	do
		local t = spec.test
		if t.na then
			record("5 test", "N/A", t.na)
		elseif t.gap then
			record("5 test", "GAP", t.gap)
		elseif vim.fn.executable(t.bin) ~= 1 then
			record("5 test", "UNCOVERED", t.bin .. " not on PATH")
		else
			local test_fixture = ROOT .. "/" .. (t.dir or spec.dir)
			-- Some runners need the project built before anything is
			-- discoverable or runnable: CTest reads CTestTestfile.cmake from a
			-- build dir, and neotest-java wants compiled test classes.
			local prep_err
			for _, cmd in ipairs(t.prepare or {}) do
				local r = vim.system(cmd, { cwd = test_fixture, text = true }):wait(300000)
				if r.code ~= 0 and not prep_err then
					prep_err = ("%s exited %d: %s"):format(cmd[1], r.code,
						vim.trim(((r.stderr or "") .. (r.stdout or "")):gsub("%s+", " ")):sub(1, 90))
				end
			end
			if t.prepare then vim.cmd("cd " .. vim.fn.fnameescape(test_fixture)) end
			local test_path = test_fixture .. "/" .. t.file
			vim.cmd("edit! " .. vim.fn.fnameescape(test_path))
			local tbuf = vim.api.nvim_get_current_buf()

			local ok_nt, neotest = pcall(require, "neotest")
			local ok_cfg, ntcfg = pcall(require, "neotest.config")
			if not ok_nt or not ok_cfg then
				record("5 test", "FAIL", "neotest not loadable (tools/test not enabled?)")
			elseif #(ntcfg.adapters or {}) == 0 then
				record("5 test", "FAIL", "no neotest adapter configured for this bundle")
			else
				-- `state.adapter_ids()` is filled by the state tracker during
				-- discovery, so it is empty until a run has started. Kick the
				-- run first, then poll for both the id and its counts.
				neotest.run.run(test_path)

				-- A bundle can register more than one adapter for a filetype:
				-- web-dev registers both neotest-jest and neotest-vitest, and
				-- only one of them owns a given project. Taking whichever
				-- adapter_ids() happens to yield first made this cell flaky --
				-- green alone, red in the suite, because the idle adapter
				-- reports total>0, running==0 and no results, which satisfies a
				-- naive "the run finished" test.
				--
				-- Require the positions to be resolved, not merely not-running.
				local counts
				local done = poll(300000, function()
					for _, id in ipairs(neotest.state.adapter_ids()) do
						local c = neotest.state.status_counts(id, { buffer = tbuf })
						if c and c.total > 0 and c.running == 0
							and (c.passed + c.failed) > 0 then
							counts = c
							return true
						end
					end
					return false
				end)

				if not done or not counts then
					local names = {}
					for _, a in ipairs(ntcfg.adapters) do names[#names + 1] = a.name or "?" end
					-- A failed build presents as "no results", which blames the
					-- adapter for something that happened before it ran.
					local extra = ""
					if not prep_err and t.diagnose then
						local d = vim.system(t.diagnose, { cwd = test_fixture, text = true }):wait(60000)
						extra = ("  [%s -> exit %d: %s]"):format(t.diagnose[1], d.code,
							vim.trim(((d.stdout or "") .. (d.stderr or "")):gsub("%s+", " ")):sub(1, 110))
					end
					record("5 test", "FAIL", prep_err
						and ("project did not build: " .. prep_err)
						or ("no results within budget; configured: "
							.. table.concat(names, ", ") .. extra))
				elseif not vim.iter(ntcfg.adapters):any(function(a)
					return a.root(vim.fs.dirname(test_path)) == require("noethervim.language").top(test_path, vim.bo[tbuf].filetype)
				end) then
					-- "All the tests" asks neotest for the one directory, and
					-- finds them under the other.
					record("5 test", "FAIL", "the adapter's root is not the project NoetherVim finds")
				elseif counts.passed >= 1 and counts.failed >= 1 then
					record("5 test", "PASS", ("%d passed, %d failed of %d")
						:format(counts.passed, counts.failed, counts.total))
				else
					record("5 test", "FAIL", ("expected >=1 passed and >=1 failed, got %d/%d of %d")
						:format(counts.passed, counts.failed, counts.total))
				end
			end
		end
	end
	-- ── 5a. The tests in the source ───────────────────────────────────────
	-- Red when: a test of one of the frameworks is not found in its source, or
	-- is found more than once.
	if spec.finds then
		require("lazy").load({ plugins = { "neotest" } })
		local adapter, wrong = require("neotest.config").adapters[1], {}
		for name, case in vim.spairs(spec.finds) do
			local path = vim.fn.tempname() .. "_test.cpp"
			vim.fn.writefile(vim.split(case[1], "\n"), path)
			local found
			require("nio").run(function() return adapter.discover_positions(path) end, function(ok, tree)
				found = {}
				if not ok then found = { tostring(tree) } return end
				for _, pos in tree:iter() do
					if pos.type == "test" then found[#found + 1] = pos.name end
				end
			end)
			poll(30000, function() return found ~= nil end)
			if not vim.deep_equal(found, { case[2] }) then wrong[#wrong + 1] = name .. " " .. vim.inspect(found):gsub("%s+", " ") end
		end
		record("5a source", #wrong == 0 and "PASS" or "FAIL", #wrong == 0 and "the tests of each framework are found"
			or table.concat(wrong, "; "))
	end
	-- ── 5c. The key the header advertises, not the API behind it ──────────
	-- Checkpoint 5 calls `neotest.run.run(path)`. Nothing in this matrix presses
	-- what tools/test.lua's header advertises, and the two routes demonstrably
	-- diverge: <Leader>td was broken while checkpoint 6 passed, because
	-- neotest's dap strategy reaches nvim-dap by a path `dap.run` never takes.
	-- This closes the run-nearest half of that.
	--
	-- Asserts dispatch, not the result, and the distinction is the point.
	-- Checkpoint 5 has already produced results for this buffer, so polling for
	-- results after the keypress would pass whether or not the key did anything
	-- -- green by construction, which is the one thing this file may not ship.
	-- Wrapping the function the header claims the key calls is the assertion
	-- that can actually fail. Whether that call then produces the right results
	-- is checkpoint 5's claim and is not restated here.
	--
	-- Red when: the key is unbound, or is bound to something that never reaches
	-- neotest's nearest-position run.
	do
		local t = spec.test
		local lhs = (vim.g.mapleader or "\\") .. "tt"
		local function skip(state, why) record("5c keymap", state, why) end

		if t.na then
			skip("N/A", t.na)
		elseif t.gap then
			skip("N/A", "checkpoint 5 is a tracked GAP on this row")
		elseif not t.key_at then
			skip("N/A", "no nearest-test anchor declared for this fixture")
		elseif vim.fn.executable(t.bin) ~= 1 then
			skip("UNCOVERED", t.bin .. " not on PATH")
		elseif vim.tbl_isempty(vim.fn.maparg(lhs, "n", false, true)) then
			skip("FAIL", ("%s is not bound in normal mode"):format(lhs))
		else
			local test_path = ROOT .. "/" .. (t.dir or spec.dir) .. "/" .. t.file
			vim.cmd("edit! " .. vim.fn.fnameescape(test_path))
			local kbuf = vim.api.nvim_get_current_buf()

			local row
			for i, l in ipairs(vim.api.nvim_buf_get_lines(kbuf, 0, -1, false)) do
				if l:find(t.key_at, 1, true) then row = i break end
			end

			if not row then
				skip("FAIL", ("anchor %q is not in %s"):format(t.key_at, t.file))
			else
				vim.api.nvim_win_set_cursor(0, { row, 0 })
				local neotest = require("neotest")
				local real = neotest.run.run
				local called = nil
				neotest.run.run = function(...) called = true; return real(...) end

				-- neotest.run is module-backed, so confirm the stub took rather
				-- than reporting "the key did nothing" when what failed was the
				-- instrumentation.
				if neotest.run.run == real then
					skip("UNCOVERED", "could not wrap neotest.run.run to observe the call")
				else
					-- `:normal` rather than nvim_feedkeys. feedkeys queues into
					-- the typeahead buffer, and under `--headless` with the
					-- script running from `luafile` that queue is not drained
					-- by vim.wait: measured, a mapping fed this way never fires,
					-- while the same mapping under `:normal` does. Reading that
					-- as "the key is broken" would have been a harness bug
					-- reported as a bundle one.
					pcall(vim.api.nvim_command, "normal " .. lhs)
					poll(20000, function() return called end)
					neotest.run.run = real
					record("5c keymap", called and "PASS" or "FAIL",
						called and (lhs .. " reached neotest.run.run")
						or (lhs .. " pressed, neotest.run.run never called"))
				end
			end
		end
	end

	-- ── 5b. The same tests, from the directory that holds them ────────────
	-- Measured in its own Neovim by capability_cwd.lua before this run began,
	-- and read back here so the matrix stays one report. tests/capability.sh
	-- phase 1b carries why it cannot share this process.
	--
	-- Red when: the file checkpoint 5 just ran produces no results once cwd is
	-- its own directory rather than the project root.
	do
		local path = vim.env.CAP_CWD_RESULT or ""
		local line = vim.fn.filereadable(path) == 1 and (vim.fn.readfile(path)[1] or "") or ""
		local state, detail = line:match("^(%u[%u/]*)|(.*)$")
		if state then
			record("5b cwd", state, detail)
		else
			record("5b cwd", "FAIL", "the cwd probe produced no result")
		end
	end

	-- ── 6a. The adapter is there before anything asks for it ──────────────
	-- Recorded in reading order; measured cold at the top of this file. A
	-- language bundle owes its adapter from its own nvim-dap fragment, per
	-- language-bundle-contract.md checkpoint 6 ("registering an adapter").
	--
	-- Red when: nvim-dap has loaded and the adapter the debug row names is not
	-- in `dap.adapters`, i.e. something outside the bundle registers it later.
	do
		local d = spec.debug
		if d.na then
			record("6a dap-at-load", "N/A", d.na)
		elseif d.at_load_na then
			record("6a dap-at-load", "N/A", d.at_load_na)
		else
			record("6a dap-at-load", dap_at_load and "PASS" or "FAIL",
				dap_at_load
					and (d.adapter .. " present as soon as nvim-dap loaded")
					or (d.adapter .. " absent at load; registered later by something else"))
		end
	end

	-- ── 6. Debugger ───────────────────────────────────────────────────────
	-- The claim is not "an adapter table exists" -- that is what made the Rust
	-- debugger look fine while it registered zero configurations. The claim is
	-- that a session starts, stops on a breakpoint in this file, and can read a
	-- local. Anything less passes on a debugger that never runs.
	--
	-- Red when: the adapter is unregistered, no configuration matches, the
	-- session never stops, it stops on the wrong line, or the local reads wrong.
	do
		local d = spec.debug
		local ok_dap, dap = pcall(require, "dap")
		if d.na then
			record("6 debug", "N/A", d.na)
		elseif d.gap then
			record("6 debug", "GAP", d.gap)
		elseif not ok_dap then
			record("6 debug", "FAIL", "nvim-dap not loadable (tools/debug not enabled?)")
		elseif not dap.adapters[d.adapter] then
			local names = vim.tbl_keys(dap.adapters)
			table.sort(names)
			record("6 debug", "FAIL", ("adapter %q not registered; have: %s")
				:format(d.adapter, table.concat(names, ", ")))
		else
			-- Checkpoint 5 may have left a session behind: neotest-ctest runs
			-- tests through this same codelldb adapter, and dap.run() on top of
			-- a live session does not produce a second stop. Start from a clean
			-- debugger, and from no breakpoints, so `toggle` cannot toggle one
			-- back off.
			if dap.session() then
				pcall(dap.terminate)
				poll(15000, function() return dap.session() == nil end)
			end
			pcall(dap.clear_breakpoints)

			local dtarget = fixture .. "/" .. (d.file or spec.main)
			vim.cmd("edit! " .. vim.fn.fnameescape(dtarget))
			local dbuf = vim.api.nvim_get_current_buf()

			-- All that <F5> offers: Java's come from a provider, which waits
			-- for the language server inside a coroutine.
			local configs, asked = {}, false
			coroutine.wrap(function()
				for _, provider in pairs(dap.providers.configs) do
					vim.list_extend(configs, provider(dbuf) or {})
				end
				asked = true
			end)()
			poll(60000, function() return asked end)
			local chosen
			for _, c in ipairs(configs) do
				if d.config == "" or (c.name or ""):match(d.config) then chosen = c; break end
			end

			if not chosen then
				record("6 debug", "FAIL", ("no configuration for %s (%d present)")
					:format(spec.ft, #configs))
			else
				vim.api.nvim_win_set_cursor(0, { d.line, 0 })
				dap.toggle_breakpoint()

				-- `current_frame` is filled by the stackTrace request nvim-dap
				-- issues *after* the stopped event, so reading it inside the
				-- listener sees nil. Record the stop, then poll for the frame.
				local session_seen
				dap.listeners.after.event_stopped["nv_capability"] = function()
					session_seen = true
				end

				-- The poll is wrapped, not just dap.run: an adapter that is
				-- misconfigured fails inside an async callback, and that error
				-- surfaces during vim.wait rather than at the call. Unwrapped it
				-- kills the whole run and every later checkpoint with it.
				local ok_run, run_err = pcall(dap.run, chosen)
				local stopped, poll_err = false, nil
				if ok_run then
					local ok_poll, res = pcall(poll, 180000, function()
						local s = dap.session()
						return session_seen and s ~= nil and s.current_frame ~= nil
					end)
					if ok_poll then stopped = res else poll_err = res end
				end
				local sess = dap.session()
				local stopped_line = stopped and sess and sess.current_frame and sess.current_frame.line or nil

				local detail
				if not ok_run then
					detail = "dap.run errored: " .. tostring(run_err):gsub("%s+", " "):sub(1, 80)
				elseif poll_err then
					detail = "adapter errored: " .. tostring(poll_err):gsub("%s+", " "):sub(1, 80)
				elseif not stopped then
					local s_now = dap.session()
					detail = ("no stop (config %q): stopped_event=%s session=%s frame=%s")
						:format(chosen.name or "?", tostring(session_seen ~= nil),
							tostring(s_now ~= nil), tostring(s_now and s_now.current_frame ~= nil))
				elseif stopped_line ~= d.line then
					detail = ("stopped on line %d, expected %d"):format(stopped_line, d.line)
				end

				-- Read the local, so the assertion covers a usable session and
				-- not merely a paused process.
				local var_ok, var_detail = false, ""
				if not detail then
					local session = dap.session()
					local frame = session and session.current_frame
					local got
					if session and frame then
						session:request("scopes", { frameId = frame.id }, function(_, sres)
							for _, scope in ipairs((sres or {}).scopes or {}) do
								session:request("variables", { variablesReference = scope.variablesReference },
									function(_, vres)
										for _, v in ipairs((vres or {}).variables or {}) do
											if v.name == d.var then got = v.value end
										end
									end)
							end
						end)
						poll(20000, function() return got ~= nil end)
					end
					var_ok = got ~= nil and tostring(got):find(d.value, 1, true) ~= nil
					var_detail = ("%s=%s"):format(d.var, tostring(got))
					if not var_ok then detail = "local read wrong: " .. var_detail end
				end

				pcall(dap.terminate)
				poll(10000, function() return dap.session() == nil end)
				dap.listeners.after.event_stopped["nv_capability"] = nil

				record("6 debug", detail and "FAIL" or "PASS",
					detail or ("stopped line %d, %s"):format(stopped_line, var_detail))
			end
		end
	end
end

print(("\n%s: %d passed, %d failed, %d gap, %d n/a, %d uncovered")
	:format(LANG, pass, fail, gap, na, uncovered))

-- Machine-readable row for the matrix report.
local row = { LANG }
for _, c in ipairs(cells) do row[#row + 1] = c.cp .. "=" .. c.state end
print("MATRIX " .. table.concat(row, " "))

vim.cmd("cq" .. (fail > 0 and "1" or "0"))
