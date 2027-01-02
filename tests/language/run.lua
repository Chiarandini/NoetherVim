-- tests/language/run.lua: what would run here?
--
--   nvim --clean --headless -l tests/language/run.lua [pattern]
--
-- One small project tree per layout the official tools make, and the command
-- NoetherVim should answer with. No toolchain is needed: PATH holds stubs,
-- and no command is started (tests/capability.sh runs real ones). A case is a tree, a file in it, and for `file` and
-- `project` the expected command, `{ cmd, cwd }` or, with `!`, a part of the
-- message said instead.

---@diagnostic disable: duplicate-set-field
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(root)
local tmp = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")) .. "/lang"
vim.fn.mkdir(tmp .. "/bin", "p")
for _, kind in ipairs({ "config", "data", "state", "cache" }) do vim.env["XDG_" .. kind:upper() .. "_HOME"] = tmp .. "/" .. kind end
vim.env.PATH = tmp .. "/bin:/usr/bin:/bin"
vim.env.VIRTUAL_ENV, vim.env.CONDA_PREFIX, vim.env.CONDA_DEFAULT_ENV = nil, nil, nil
vim.env.CC, vim.env.CXX = nil, nil

--- A text of `->target` makes a symbolic link.
local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  if text and text:sub(1, 2) == "->" then return assert(vim.uv.fs_symlink(text:sub(3), path)) end
  local fd = assert(io.open(path, "w"))
  fd:write(text or "")
  fd:close()
  if path:find("bin/", 1, true) then vim.uv.fs_chmod(path, 493) end
end
local function stub(name, body)
  write(tmp .. "/bin/" .. name, "#!/bin/sh\n" .. (body or "exit 0") .. "\n")
  vim.uv.fs_chmod(tmp .. "/bin/" .. name, 493)
end
for _, name in ipairs({ "python3", "uv", "cargo", "rustc", "go", "cmake", "make", "cc", "c++", "java", "mvn", "gradle",
  "meson", "npm", "pnpm", "yarn", "bun", "lua", "xdg-open" }) do stub(name) end
stub("node", "echo v24.1.0")
stub("poetry", 'test -f penv && echo "$PWD/penv-dir/bin/python" || exit 1')

local PY = "python3"
local V = ".venv/bin/python"
local OUT = "CACHE"

--- A CMake build directory that has answered the File API query.
local function cmake_reply(targets)
  local files = { ["build/CMakeCache.txt"] = "",
    ["build/.cmake/api/v1/reply/index-1.json"] = vim.json.encode({ reply = {
      ["codemodel-v2"] = { jsonFile = "model.json" }, ["cmakeFiles-v1"] = { jsonFile = "files.json" } } }),
    ["build/.cmake/api/v1/reply/files.json"] = vim.json.encode({ inputs = { { path = "CMakeLists.txt" } } }) }
  local refs = {}
  for name, sources in pairs(targets) do
    refs[#refs + 1] = { name = name, jsonFile = name .. ".json" }
    files["build/.cmake/api/v1/reply/" .. name .. ".json"] = vim.json.encode({ name = name, type = "EXECUTABLE",
      artifacts = { { path = name } }, sources = vim.tbl_map(function(s) return { path = s } end, sources) })
  end
  files["build/.cmake/api/v1/reply/model.json"] = vim.json.encode({ configurations = { { name = "Debug", targets = refs } } })
  return files
end

local GOMAIN, GOLIB = "package main\nfunc main() {}\n", "package lib\n"
local JMAIN = "package com.x;\npublic class App {\n  public static void main(String[] a) {}\n}\n"

-- In an expected command `@` is the tree's directory.
local cases = {
  -- Python
  { "py loose", { ["a.py"] = "print(1)" }, "a.py", file = { "'" .. PY .. "' -u '@/a.py'", "@" }, project = "!No Python project" },
  { "py uv", { ["pyproject.toml"] = '[project]\nname="d"', ["uv.lock"] = "", ["main.py"] = "", [V] = "" }, "main.py",
    file = { "'@/.venv/bin/python' -u '@/main.py'", "@" }, project = { "'@/.venv/bin/python' -u main.py", "@" } },
  { "py uv, no .venv yet", { ["pyproject.toml"] = '[project]\nname="d"', [".python-version"] = "3.13", ["main.py"] = "" }, "main.py",
    file = { "uv run python -u '@/main.py'", "@" }, project = { "uv run python -u main.py", "@" } },
  { "py uv ignores the shell's", { ["pyproject.toml"] = "[tool.uv]", ["main.py"] = "", ["../shellenv/bin/python"] = "" }, "main.py",
    shell = "shellenv", file = { "uv run python -u '@/main.py'", "@" } },
  { "py .venv before the shell's", { ["requirements.txt"] = "", [V] = "", ["a.py"] = "", ["../shellenv/bin/python"] = "" }, "a.py",
    shell = "shellenv", file = { "'@/.venv/bin/python' -u '@/a.py'", "@" } },
  { "py the shell's", { ["a.py"] = "", ["../shellenv/bin/python"] = "" }, "a.py",
    shell = "shellenv", file = { "'" .. tmp .. "/tree/shellenv/bin/python' -u '@/a.py'", "@" } },
  { "py workspace member", { ["uv.lock"] = "", [".git/HEAD"] = "", [V] = "", ["packages/m/pyproject.toml"] = "[project]",
    ["packages/m/a.py"] = "" }, "packages/m/a.py", file = { "'@/.venv/bin/python' -u '@/packages/m/a.py'", "@/packages/m" } },
  { "py .venv file", { [".venv"] = "envs/x\n", ["envs/x/bin/python"] = "", ["a.py"] = "" }, "a.py",
    file = { "'@/envs/x/bin/python' -u '@/a.py'", "@" } },
  { "py .venv whose Python is gone", { [".venv/bin/python"] = "->/nowhere/python3", ["a.py"] = "" }, "a.py", file = "!then make it again" },
  { "py pixi", { ["pixi.toml"] = "", [".pixi/envs/default/bin/python"] = "", ["a.py"] = "" }, "a.py",
    file = { "'@/.pixi/envs/default/bin/python' -u '@/a.py'", "@" } },
  { "py poetry", { ["pyproject.toml"] = "[tool.poetry]", penv = "", ["penv-dir/bin/python"] = "", ["a.py"] = "" }, "a.py",
    file = { "'@/penv-dir/bin/python' -u '@/a.py'", "@" } },
  { "py poetry, none", { ["pyproject.toml"] = "[tool.poetry]", ["a.py"] = "" }, "a.py",
    file = { "'" .. PY .. "' -u '@/a.py'", "@", note = "poetry install" } },
  { "py relative import", { ["src/p/__init__.py"] = "", ["src/p/q/__init__.py"] = "", ["src/p/q/m.py"] = "from . import x\n" }, "src/p/q/m.py",
    file = { "'" .. PY .. "' -u -m p.q.m", "@/src" } },
  { "py package, no relative import", { ["p/__init__.py"] = "", ["p/m.py"] = "import os\n" }, "p/m.py",
    file = { "'" .. PY .. "' -u '@/p/m.py'", "@/p" } },
  { "py inline script", { ["s.py"] = "# /// script\n# dependencies = ['rich']\n# ///\n" }, "s.py",
    file = { "uv run --script '@/s.py'", "@" } },
  { "py one script", { ["pyproject.toml"] = '[project]\nname="d"\n[project.scripts]\nd = "d:main"\n[tool.ruff]\nx = 1', ["uv.lock"] = "",
    [V] = "", [".venv/bin/d"] = "", ["src/d/__init__.py"] = "" }, "src/d/__init__.py", project = { "'@/.venv/bin/d'", "@" } },
  { "py two scripts", { ["pyproject.toml"] = '[project.scripts]\na = "d:a"\nb = "d:b"', ["uv.lock"] = "", ["x.py"] = "" }, "x.py",
    project = "?a|b" },
  { "py __main__", { ["pyproject.toml"] = "", [V] = "", ["src/d/__main__.py"] = "" }, "src/d/__main__.py",
    project = { "'@/.venv/bin/python' -u -m d", "@/src" } },
  { "py installed package", { ["pyproject.toml"] = '[tool.uv.workspace]\nmembers = ["p/*"]', ["uv.lock"] = "", [V] = "",
    [".venv/lib/python3.12/site-packages/my_app-1.dist-info/x"] = "", ["p/a/pyproject.toml"] = '[project]\nname = "my-app"\n[project.scripts]\nrun-it = "a:f"',
    [".venv/bin/run-it"] = "", ["p/a/src/a/__init__.py"] = "", ["p/a/src/a/m.py"] = "import os\n" }, "p/a/src/a/m.py", args = "x.json",
    file = { "'@/.venv/bin/python' -u -m a.m x.json", "@" }, project = { "'@/.venv/bin/run-it' x.json", "@" } },
  { "py script's module", { ["pyproject.toml"] = '[project]\nname = "app"\n[project.scripts]\nrun-it = "app.cli:main"', [V] = "",
    [".venv/lib/python3.12/site-packages/app-1.dist-info/x"] = "", [".venv/bin/run-it"] = "", ["src/app/__init__.py"] = "",
    ["src/app/cli.py"] = "def main(): pass\n" }, "src/app/cli.py", file = { "'@/.venv/bin/run-it'", "@" } },
  { "py workspace library", { ["pyproject.toml"] = '[tool.uv.workspace]\nmembers = ["p/*"]', ["uv.lock"] = "", [V] = "",
    ["p/a/pyproject.toml"] = '[project.scripts]\nrun-it = "a:f"', [".venv/bin/run-it"] = "", ["p/l/pyproject.toml"] = "[project]",
    ["p/l/src/l/m.py"] = "" }, "p/l/src/l/m.py", project = { "'@/.venv/bin/run-it'", "@" } },
  { "py tests", { ["pyproject.toml"] = "", [V] = "", [".venv/lib/python3.12/site-packages/pytest/__init__.py"] = "", ["tests/test_a.py"] = "def test_a(): pass\n" },
    "tests/test_a.py", file = { "'@/.venv/bin/python' -m pytest '@/tests/test_a.py'", "@" } },
  { "py django", { ["manage.py"] = "import os\nos.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')\n", ["pyproject.toml"] = "", [V] = "", ["shop/tests.py"] = "", ["shop/apps.py"] = "" }, "shop/tests.py", args = "4000",
    file = { "'@/.venv/bin/python' manage.py test shop.tests", "@" }, project = { "'@/.venv/bin/python' -u manage.py runserver 4000", "@", takes = "runserver" } },
  { "py a manage.py that is not Django's", { ["manage.py"] = "", ["pyproject.toml"] = "", [V] = "", ["tests.py"] = "" }, "tests.py",
    file = { "'@/.venv/bin/python' -u '@/tests.py'", "@" }, project = "!Nothing to run" },
  { "py unittest", { ["pyproject.toml"] = "", [V] = "", ["tests/test_a.py"] = "import unittest\n" }, "tests/test_a.py",
    file = { "'@/.venv/bin/python' -m unittest 'tests/test_a.py'", "@" } },
  { "py conda", { ["environment.yml"] = "name: shop\n", ["../../home/.conda/environments.txt"] = tmp .. "/envs/other\n" .. tmp .. "/envs/shop\n",
    ["../../envs/shop/bin/python"] = "", ["../../envs/other/bin/python"] = "", ["a.py"] = "" }, "a.py", file = { "'" .. tmp .. "/envs/shop/bin/python' -u '@/a.py'", "@" } },
  { "py conda, none made", { ["environment.yml"] = "name: cart\n", ["a.py"] = "" }, "a.py",
    file = { "'" .. PY .. "' -u '@/a.py'", "@", note = "conda env create -f environment.yml" } },
  { "py no entry point", { ["pyproject.toml"] = "", ["x.py"] = "" }, "x.py", project = "!Nothing to run" },
  { "py under package.json", { ["package.json"] = "{}", ["tools/a.py"] = "" }, "tools/a.py", project = "!No Python project" },

  -- Rust
  { "rs loose", { ["a.rs"] = "" }, "a.rs", file = { "rustc --edition 2024 -g '@/a.rs' -o 'CACHE/a' && 'CACHE/a'", "@" }, project = "!No Rust" },
  { "rs bin", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/main.rs"] = "" }, "src/main.rs", file = { "cargo run", "@" }, project = { "cargo run", "@" } },
  { "rs lib", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/lib.rs"] = "" }, "src/lib.rs", file = { "cargo test", "@" }, project = { "cargo test", "@" } },
  { "rs example", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/lib.rs"] = "", ["examples/e.rs"] = "" }, "examples/e.rs",
    file = { "cargo run --example e", "@" } },
  { "rs src/bin", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/main.rs"] = "", ["src/bin/two.rs"] = "" }, "src/bin/two.rs",
    file = { "cargo run --bin two", "@" }, project = "?d|two" },
  { "rs main of two", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/main.rs"] = "", ["src/bin/two.rs"] = "" }, "src/main.rs",
    file = { "cargo run --bin d", "@" } },
  { "rs default-run", { ["Cargo.toml"] = '[package]\nname = "d"\ndefault-run = "d"', ["src/main.rs"] = "", ["src/bin/two.rs"] = "" }, "src/main.rs",
    project = { "cargo run", "@" } },
  { "rs [[bin]]", { ["Cargo.toml"] = '[package]\nname = "d"\n[[bin]]\nname = "k"\npath = "k.rs"\n[dependencies]\n', ["k.rs"] = "", ["src/lib.rs"] = "" }, "src/lib.rs",
    project = { "cargo run", "@" } },
  { "rs required features", { ["Cargo.toml"] = '[package]\nname = "d"\n[[bin]]\nname = "a"\npath = "src/bin/a.rs"\n[[bin]]\nname = "b"\nrequired-features = ["x", "y"]\n[[example]]\nname = "e"\nrequired-features = ["z"]',
    ["src/bin/a.rs"] = "", ["src/bin/b.rs"] = "" }, "src/bin/b.rs", file = { "cargo run --bin b --features x,y", "@", takes = "b" }, project = "?a|b" },
  { "rs a feature of another program", { ["Cargo.toml"] = '[package]\nname = "d"\n[[bin]]\nname = "a"\n[[bin]]\nname = "b"\nrequired-features = ["x"]',
    ["src/bin/a.rs"] = "", ["src/bin/b.rs"] = "" }, "src/bin/a.rs", file = { "cargo run --bin a", "@", takes = "a" } },
  { "rs arguments", { ["Cargo.toml"] = '[package]\nname = "d"', ["src/main.rs"] = "" }, "src/main.rs", args = "--n 3", file = { "cargo run -- --n 3", "@" } },

  { "rs workspace program", { ["Cargo.toml"] = '[workspace]\nmembers = ["crates/*"]', ["crates/l/Cargo.toml"] = '[package]\nname = "l"',
    ["crates/l/src/lib.rs"] = "", ["crates/a/Cargo.toml"] = '[package]\nname = "a"', ["crates/a/src/main.rs"] = "" }, "crates/a/src/main.rs",
    args = "x.json", file = { "cargo run -p a -- x.json", "@" }, project = { "cargo run -p a -- x.json", "@" } },
  { "rs workspace library", { ["Cargo.toml"] = '[workspace]\nmembers = ["crates/*"]', ["crates/l/Cargo.toml"] = '[package]\nname = "l"',
    ["crates/l/src/lib.rs"] = "", ["crates/a/Cargo.toml"] = '[package]\nname = "a"', ["crates/a/src/main.rs"] = "" }, "crates/l/src/lib.rs",
    args = "x.json", file = { "cargo test -p l", "@" }, project = { "cargo run -p a -- x.json", "@" } },
  { "rs workspace, two programs", { ["Cargo.toml"] = '[workspace]\nmembers = ["l", "a"]', ["l/Cargo.toml"] = '[package]\nname = "l"',
    ["l/src/lib.rs"] = "", ["l/tests/t.rs"] = "", ["a/Cargo.toml"] = '[package]\nname = "a"', ["a/src/main.rs"] = "", ["a/src/bin/b.rs"] = "" }, "l/tests/t.rs",
    file = { "cargo test -p l --test t", "@" }, project = "?a|b" },

  -- Go
  { "go loose", { ["a.go"] = GOMAIN }, "a.go", file = { "go run '@/a.go'", "@" }, project = "!No Go module" },
  { "go root main", { ["go.mod"] = "", ["main.go"] = GOMAIN, ["util.go"] = "package main" }, "main.go", file = { "go run .", "@" }, project = { "go run .", "@" } },
  { "go cmd", { ["go.mod"] = "", ["cmd/srv/main.go"] = GOMAIN, ["lib/l.go"] = GOLIB }, "cmd/srv/main.go",
    file = { "go run './cmd/srv'", "@" }, project = { "go run './cmd/srv'", "@" } },
  { "go library file", { ["go.mod"] = "", ["lib/l.go"] = GOLIB, ["cmd/a/m.go"] = GOMAIN, ["cmd/b/m.go"] = GOMAIN }, "lib/l.go",
    file = { "go test -v", "@/lib" }, project = "?a|b" },
  { "go program in the wrong package", { ["go.mod"] = "", ["hello.go"] = "package gonew\nfunc main() {}\n" }, "hello.go", file = "!`package gonew`" },
  { "go ignored file", { ["go.mod"] = "", ["gen.go"] = "//go:build ignore\n\npackage main\n" }, "gen.go", file = { "go run '@/gen.go'", "@" }, project = { "go test ./...", "@" } },

  -- C and C++
  { "c loose", { ["a.c"] = "" }, "a.c", file = { "cc -g -Wall '@/a.c' -o 'CACHE/a' -lm && 'CACHE/a'", "@" }, project = "!No C or C++ project" },
  { "cpp loose", { ["a.cpp"] = "" }, "a.cpp", file = { "c++ -std=c++17 -g -Wall '@/a.cpp' -o 'CACHE/a' && 'CACHE/a'", "@" } },
  { "cpp compile_flags", { ["compile_flags.txt"] = "-std=c++23\n-Iinclude\n", ["a.cpp"] = "" }, "a.cpp",
    file = { "c++ -g '-std=c++23' '-Iinclude' '@/a.cpp' -o 'CACHE/a' && 'CACHE/a'", "@" } },
  { "c two files", { ["main.c"] = '#include "util.h"\nint main(void) {}', ["util.h"] = "", ["util.c"] = '#include "deep.h"', ["deep.h"] = "",
    ["deep.c"] = "", ["other.c"] = "" }, "main.c",
    file = { "cc -g -Wall '@/main.c' '@/util.c' '@/deep.c' -o 'CACHE/main' -lm && 'CACHE/main'", "@", note = "Compiled together with util.c, deep.c" } },
  { "c header", { ["a.h"] = "" }, "a.h", ft = "c", file = "!header is not a program" },
  { "make run", { Makefile = "all:\n\tcc\nrun: all\n\t./a\n", ["src/a.c"] = "" }, "src/a.c", file = { "make && make run", "@" }, project = { "make && make run", "@" } },
  { "make only", { Makefile = "all:\n\tcc\n", ["a.c"] = "" }, "a.c", project = { "make", "@", note = "Built only" } },
  { "cmake one", vim.tbl_extend("error", { ["CMakeLists.txt"] = "project(d)", ["src/CMakeLists.txt"] = "add_executable(app main.cpp)", ["src/main.cpp"] = "" },
    cmake_reply({ app = { "src/main.cpp" } })), "src/main.cpp", file = { "cmake --build '@/build' --parallel --target 'app' && '@/build/app'", "@" } },
  { "cmake this file's", vim.tbl_extend("error", { ["CMakeLists.txt"] = "project(d)", ["a.cpp"] = "", ["b.cpp"] = "" },
    cmake_reply({ a = { "a.cpp" }, b = { "b.cpp" } })), "b.cpp", file = { "cmake --build '@/build' --parallel --target 'b' && '@/build/b'", "@" } },
  { "cmake asks", vim.tbl_extend("error", { ["CMakeLists.txt"] = "project(d)", ["a.cpp"] = "", ["b.cpp"] = "", ["l.cpp"] = "" },
    cmake_reply({ a = { "a.cpp" }, b = { "b.cpp" } })), "l.cpp", project = "?a|b" },
  { "make, a file with a target", { Makefile = "shop: main.o\n\ntest_a: test_a.o\n", ["test_a.c"] = "int main(void) {}" }, "test_a.c",
    file = { "make 'test_a' && './test_a'", "@", takes = "test_a" } },
  { "meson", { ["meson.build"] = "project('shop', 'c')", ["build/meson-info/intro-targets.json"] = vim.json.encode({
      { name = "shop", type = "executable", filename = { "/b/shop" }, target_sources = { { sources = { "/x/main.c" } } } },
      { name = "test_order", type = "executable", filename = { "/b/test_order" }, target_sources = {} },
      { name = "order", type = "static library", filename = { "/b/liborder.a" } } }),
    ["build/meson-info/intro-tests.json"] = vim.json.encode({ { cmd = { "/b/test_order" } } }), ["src/meson.build"] = "", ["src/a.c"] = "" }, "src/a.c",
    args = "-v", file = { "meson compile -C 'build' 'shop:executable' && '/b/shop' -v", "@", takes = "shop" } },
  { "meson, no program", { ["meson.build"] = "project('shop', 'c')", ["build/meson-info/intro-targets.json"] = "[]", ["a.c"] = "" }, "a.c",
    project = { "meson compile -C 'build'", "@", note = "Built only" } },

  -- Java
  { "java loose", { ["App.java"] = JMAIN }, "App.java", file = { "java '@/App.java'", "@" }, project = "!No Java project" },
  { "maven", { ["pom.xml"] = "<project/>", ["src/main/java/com/x/App.java"] = JMAIN }, "src/main/java/com/x/App.java",
    file = { "mvn -q compile exec:java -Dexec.mainClass=com.x.App", "@" }, project = { "mvn -q compile exec:java -Dexec.mainClass=com.x.App", "@" } },
  { "maven from another file", { ["pom.xml"] = "<project/>", ["src/main/java/com/x/App.java"] = JMAIN, ["src/main/java/com/x/U.java"] = "package com.x;\nclass U {}" },
    "src/main/java/com/x/U.java", file = "!no main method", project = { "mvn -q compile exec:java -Dexec.mainClass=com.x.App", "@" } },
  { "maven wrapper, module", { ["mvnw"] = "", ["pom.xml"] = "", ["m/pom.xml"] = "<mainClass>com.x.App</mainClass>", ["m/src/main/java/com/x/App.java"] = JMAIN },
    "m/src/main/java/com/x/App.java", project = { "sh '@/mvnw' -q compile exec:java -Dexec.mainClass=com.x.App", "@/m" } },
  { "maven build of modules", { ["pom.xml"] = "<module>app</module><module>lib</module>", ["app/pom.xml"] = "<project/>", ["lib/pom.xml"] = "<project/>",
    ["app/src/main/java/com/x/App.java"] = JMAIN, ["lib/src/main/java/com/x/U.java"] = "package com.x;\nclass U {}" }, "lib/src/main/java/com/x/U.java",
    args = "a b", project = { "mvn -q -pl 'app' -am compile dependency:build-classpath -Dmdep.outputFile=target/classpath && "
      .. "java -cp \"app/target/classes:$(cat 'app/target/classpath')\" com.x.App a b", "@" } },
  { "maven test in a module", { ["pom.xml"] = "<module>app</module>", ["app/pom.xml"] = "<project/>", ["app/src/test/java/com/x/AppTest.java"] = "package com.x;\nclass AppTest {}" },
    "app/src/test/java/com/x/AppTest.java", file = { "mvn -q -pl 'app' -am test -Dtest=com.x.AppTest -Dsurefire.failIfNoSpecifiedTests=false", "@" } },
  { "gradle, from a library", { ["settings.gradle.kts"] = 'include("lib", "app")', gradlew = "", ["lib/build.gradle.kts"] = "", ["app/build.gradle.kts"] = "plugins { application }",
    ["lib/src/main/java/com/x/U.java"] = "package com.x;" }, "lib/src/main/java/com/x/U.java", project = { "sh '@/gradlew' -q --console=plain :app:run", "@/app" } },
  { "spring boot", { ["pom.xml"] = "spring-boot-maven-plugin", ["src/main/java/com/x/App.java"] = JMAIN }, "src/main/java/com/x/App.java",
    project = { "mvn -q spring-boot:run", "@" } },
  { "maven test class", { ["pom.xml"] = "", ["src/test/java/com/x/AppTest.java"] = "package com.x;\nclass AppTest {}" }, "src/test/java/com/x/AppTest.java",
    file = { "mvn -q test -Dtest=com.x.AppTest", "@" } },
  { "gradle", { ["settings.gradle"] = "", gradlew = "", ["app/build.gradle"] = "plugins { id 'application' }\nmainClass = 'com.x.App'",
    ["app/src/main/java/com/x/App.java"] = JMAIN }, "app/src/main/java/com/x/App.java",
    file = { "sh '@/gradlew' -q --console=plain :app:run", "@/app" }, project = { "sh '@/gradlew' -q --console=plain :app:run", "@/app" } },
  { "gradle library", { ["build.gradle"] = "plugins { id 'java' }", ["src/main/java/com/x/U.java"] = "package com.x;" }, "src/main/java/com/x/U.java",
    project = "!Gradle's `application` plugin" },

  -- JavaScript and TypeScript
  { "js loose", { ["a.js"] = "" }, "a.js", file = { "'node' '@/a.js'", "@" }, project = "!No JavaScript project" },
  { "ts loose, enum", { ["a.ts"] = "enum A { B }" }, "a.ts", file = { "'node' '@/a.ts'", "@", note = "enum" } },
  { "html page", { ["index.html"] = "" }, "index.html", file = { (vim.fn.executable("open") == 1 and "open" or "xdg-open") .. " '@/index.html'", "@" } },
  { "html in a project", { ["package.json"] = '{"scripts":{"dev":"vite"}}', ["index.html"] = "" }, "index.html", file = { "npm run 'dev'", "@" } },
  { "ts tsx", { ["package.json"] = "{}", ["node_modules/.bin/tsx"] = "", ["src/a.ts"] = "" }, "src/a.ts", file = { "'@/node_modules/.bin/tsx' '@/src/a.ts'", "@" } },
  { "vite", { ["package.json"] = '{"scripts":{"dev":"vite","build":"vite build"},"devDependencies":{"vite":"1"}}', ["package-lock.json"] = "", ["node_modules/x"] = "",
    ["src/App.tsx"] = "" }, "src/App.tsx", file = { "npm run 'dev'", "@" }, project = { "npm run 'dev'", "@" } },
  { "not installed", { ["package.json"] = '{"scripts":{"start":"x"},"dependencies":{"a":"1"}}', ["pnpm-lock.yaml"] = "", ["a.js"] = "" }, "a.js",
    file = { "'node' '@/a.js'", "@", note = "pnpm install" }, project = "!pnpm install" },
  { "yarn by packageManager", { ["package.json"] = '{"packageManager":"yarn@4.1.0","scripts":{"start":"x"}}', ["a.js"] = "" }, "a.js", args = "-v",
    project = { "yarn run 'start' -v", "@" } },
  { "pnpm workspace", { [".git/HEAD"] = "", ["pnpm-lock.yaml"] = "", ["pkgs/a/package.json"] = '{"scripts":{"start":"x"}}', ["pkgs/a/a.js"] = "" }, "pkgs/a/a.js",
    project = { "pnpm run 'start'", "@/pkgs/a" } },
  { "npm workspace library", { ["package.json"] = '{"name":"w","workspaces":["packages/*"],"scripts":{"test":"x"}}',
    ["packages/l/package.json"] = '{"scripts":{"build":"x"}}', ["packages/l/a.js"] = "", ["packages/a/package.json"] = '{"name":"app","scripts":{"start":"x"}}' },
    "packages/l/a.js", args = "-v", project = { "npm run 'start' -- -v", "@/packages/a" } },
  { "pnpm workspace library", { ["pnpm-workspace.yaml"] = "packages:\n  - 'p/*'\n  - q\nother:\n  - z\n", ["package.json"] = "{}", ["pnpm-lock.yaml"] = "",
    ["p/l/package.json"] = "{}", ["p/l/a.js"] = "", ["p/a/package.json"] = '{"name":"a","scripts":{"dev":"x"}}', ["q/package.json"] = '{"name":"q","scripts":{"start":"x"}}' },
    "p/l/a.js", project = "?a: dev|q: start" },
  { "npm arguments", { ["package.json"] = '{"scripts":{"start":"x"}}', ["a.js"] = "" }, "a.js", args = "-v", project = { "npm run 'start' -- -v", "@" } },
  { "other scripts", { ["package.json"] = '{"scripts":{"b":"x","a":"y"}}', ["a.js"] = "" }, "a.js", project = "?a|b" },
  { "jest in __tests__, by the script of two", { ["package.json"] = '{"devDependencies":{"jest":"30","vitest":"5"},"scripts":{"test":"jest"}}',
    ["node_modules/.bin/vitest"] = "", ["node_modules/.bin/jest"] = "", ["__tests__/a.js"] = "" }, "__tests__/a.js",
    file = { "'@/node_modules/.bin/jest' '@/__tests__/a.js'", "@" } },
  { "the runner the package names", { ["package.json"] = "{}", ["node_modules/.bin/vitest"] = "", ["node_modules/.bin/jest"] = "",
    ["p/package.json"] = '{"devDependencies":{"jest":"30"}}', ["p/a.test.js"] = "" }, "p/a.test.js",
    file = { "'@/node_modules/.bin/jest' '@/p/a.test.js'", "@/p" } },
  { "vitest file", { ["package.json"] = "{}", ["node_modules/.bin/vitest"] = "", ["a.test.ts"] = "" }, "a.test.ts",
    file = { "'@/node_modules/.bin/vitest' run '@/a.test.ts'", "@" } },

  -- The rest, and yours
  { "lua", { ["a.lua"] = "" }, "a.lua", file = { "'lua' '@/a.lua'", "@" }, project = "!how to run a lua project" },
  { "no interpreter", { ["a.R"] = "" }, "a.R", file = "!R is not installed, or not on your PATH: https://cran.r-project.org/" },
  { "unknown", { ["a.txt"] = "" }, "a.txt", file = "!does not know how to run text" },
  { "yours over ours", { ["a.py"] = "" }, "a.py", lang = { python = { file = "python3 -X dev {file}" } }, args = "x",
    file = { "python3 -X dev '@/a.py' x", "@" }, project = "!No Python project" },
  { "yours over ours, outside a project", { ["a.go"] = GOLIB }, "a.go", lang = { go = { project = "make" } }, project = "!No Go module" },
  { "yours over ours, in one", { ["go.mod"] = "", ["l/a.go"] = GOLIB }, "l/a.go", lang = { go = { project = "make" } }, args = "-v",
    project = { "make -v", "@" } },
  { "yours, by the name of another", { ["a.h"] = "int main() {}", ["go.mod"] = "" }, "a.h", ft = "gotmpl", lang = { gotmpl = "go" }, project = { "go test ./...", "@" } },
  { "yours by directory", { ["a.py"] = "" }, "a.py", run = { project = { ["@"] = "make serve" } }, project = { "make serve", "@" } },
  { "yours, a function that declines", { ["a.lua"] = "" }, "a.lua", lang = { lua = { file = function() end } }, file = { "'lua' '@/a.lua'", "@" } },
}

local run, project, config = require("noethervim.run"), require("noethervim.project"), require("noethervim.config")
local plans, arguments, output = require("noethervim.run.plan"), require("noethervim.run.arguments"), require("noethervim.run.output")
local language, python = require("noethervim.language"), require("noethervim.languages.python.project")
local kept_args = arguments.of
vim.uv.os_homedir = function() return tmp .. "/home" end
vim.o.eventignore = "all" -- only the filetype's name matters, not its plugins
local user = {}
config.get = function() return { run = user } end
--- What lua/languages/ would hold.
local own = {}
local read = { language = config.language, languages = config.languages, language_stamp = config.language_stamp }
config.language = function(ft) return own[ft] end
config.languages = function() return vim.tbl_keys(own) end
config.language_stamp = function(ft) return tostring(own[ft]) end

local failed, ran = 0, 0
local function fail(name, what) failed = failed + 1 print(("FAIL %s: %s"):format(name, what)) end

for i, case in ipairs(cases) do
  local name, files, file = case[1], case[2], case[3]
  if not arg[1] or name:find(arg[1], 1, true) then
    vim.fn.delete(tmp .. "/tree", "rf")
    local tree = tmp .. "/tree/" .. i
    for path, text in pairs(files) do write(vim.fs.normalize(tree .. "/" .. path), text) end
    -- Older than the CMake reply beside it, whatever order they were made in.
    if files["CMakeLists.txt"] then vim.uv.fs_utime(tree .. "/CMakeLists.txt", 1, 1) end
    project.shell = { VIRTUAL_ENV = case.shell and tmp .. "/tree/" .. case.shell or nil }
    user = {}
    for kind, set in pairs(case.run or {}) do
      user[kind] = {}
      for key, value in pairs(set) do user[kind][(key:gsub("@", tree))] = value end
    end
    own = case.lang or {}
    arguments.of = function() return case.args or "" end
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/" .. file))
    vim.bo.filetype = case.ft or vim.filetype.match({ buf = 0 }) or ""
    for _, kind in ipairs({ "file", "project" }) do
      local want = case[kind]
      if want then
        ran = ran + 1
        local plan
        local ok, err = pcall(plans.resolve, kind, 0, function(p) plan = p end)
        vim.wait(3000, function() return plan ~= nil or not ok end, 5)
        local function plain(s)
          return (s:gsub(vim.pesc(tmp .. "/cache/nvim/noethervim/run/") .. "%x+", OUT):gsub(vim.pesc(tree), "@"))
        end
        local label = name .. " (" .. kind .. ")"
        if not ok then fail(label, err)
        elseif not plan then fail(label, "no answer")
        elseif type(want) == "string" and want:sub(1, 1) == "!" then
          if not (plan.error or ""):find(want:sub(2), 1, true) then fail(label, ("wanted the message %q, got %s"):format(want:sub(2), vim.inspect(plan))) end
        elseif type(want) == "string" then
          local labels = vim.tbl_map(function(item) return item.label end, plan.choose and plan.choose.items or {})
          table.sort(labels)
          if table.concat(labels, "|") ~= want:sub(2) then fail(label, "wanted a choice of " .. want:sub(2) .. ", got " .. vim.inspect(plan)) end
        else
          local cmd, cwd = want[1], want[2]
          if not plan.cmd or plain(plan.cmd) ~= cmd or plain(plan.cwd) ~= cwd then
            fail(label, ("wanted\n    %s  in %s\n  got\n    %s  in %s"):format(cmd, cwd, plan.cmd and plain(plan.cmd) or vim.inspect(plan), plan.cwd and plain(plan.cwd) or "-"))
          end
          if want.takes and plan.takes ~= want.takes then fail(label, "wanted the arguments of " .. want.takes .. ", got " .. tostring(plan.takes)) end
          if want.note and not (plan.note or ""):find(want.note, 1, true) then fail(label, "wanted a note with " .. want.note .. ", got " .. tostring(plan.note)) end
        end
      end
    end
    vim.cmd("silent! bwipeout!")
  end
end
own = {}
-- Neovim looks up a filetype's options in a buffer with no name, so every
-- walk upward has to end for one, in a directory that has the markers too.
do
  local tree = tmp .. "/nameless"
  for _, name in ipairs({ "pom.xml", "pyproject.toml", "package.json", "CMakeLists.txt", "Cargo.toml", "go.mod" }) do
    write(tree .. "/" .. name, name == "package.json" and "{}" or "project(x)")
  end
  vim.cmd.cd(tree)
  debug.sethook(function() error("an endless walk upward") end, "", 5e7)
  for _, walk in ipairs({
    function(path) return python.find(path) end,
    function(path) return require("noethervim.languages.javascript.node").package_manager(project.dir(path)) end,
    function(path) return require("noethervim.languages.java.project").workspace(path) end,
    function(path) return require("noethervim.languages.c.project").root(path) end,
    function(path) return language.own_root(path, "rust") end,
    function(path) return language.own_root(path, "go") end,
  }) do
    for _, path in ipairs({ "", "a.txt", "/" }) do
      ran = ran + 1
      local ok, err = pcall(walk, path)
      if not ok then fail("nameless " .. path, err) end
    end
  end
  debug.sethook()
end
-- Where a failed run says the error is: what each tool really prints.
do
  local tree = tmp .. "/errors"
  for _, name in ipairs({ "main.py", "src/main.rs", "main.go", "main.c", "src/main/java/App.java", "App.java", "a.ts", "lib/site.py" }) do
    write(tree .. "/" .. name, "x")
  end
  local real = vim.uv.fs_realpath(tree)
  for _, case in ipairs({
    { "python", "main.py", 7, "NameError: name 'x' is not defined", {
      "Traceback (most recent call last):", '  File "' .. real .. '/main.py", line 12, in <module>', "    main()",
      '  File "' .. real .. '/main.py", line 7, in main', "    x", "NameError: name 'x' is not defined" } },
    { "python", "main.py", 3, "SyntaxError: '(' was never closed", {
      '  File "' .. real .. '/main.py", line 3', "    print(", "         ^", "SyntaxError: '(' was never closed" } },
    { "rust", "src/main.rs", 4, "cannot find value `x` in this scope", {
      "\27[1merror[E0425]: cannot find value `x` in this scope\27[0m", " --> src/main.rs:4:20", "  |" } },
    { "rust", "src/main.rs", 9, "boom", { "", "thread 'main' (123) panicked at src/main.rs:9:5:", "boom" } },
    { "go", "main.go", 9, "undefined: x", { "# example.com/demo", "./main.go:9:2: undefined: x" } },
    { "go", "main.go", 12, "panic: boom", { "panic: boom", "", "goroutine 1 [running]:", "main.main()",
      "\t" .. real .. "/main.go:12 +0x2c", "exit status 2" } },
    { "c", "main.c", 5, "use of undeclared identifier 'x'", { "main.c:5:3: error: use of undeclared identifier 'x'", "    5 |   x;" } },
    { "c", "main.c", 8, "(f(1) == 2)", { "Assertion failed: (f(1) == 2), function main, file main.c, line 8.", "make: *** [test] Abort trap: 6" } },
    { "c", "main.c", 8, "`f(1) == 2' failed.", { "test: main.c:8: main: Assertion `f(1) == 2' failed.", "make: *** [Makefile:12: test] Aborted" } },
    { "java", "src/main/java/App.java", 8, "cannot find symbol", {
      "[ERROR] COMPILATION ERROR : ", "[ERROR] " .. real .. "/src/main/java/App.java:[8,5] cannot find symbol" } },
    { "java", "src/main/java/App.java", 3, "';' expected", { "src/main/java/App.java:3: error: ';' expected" } },
    { "java", "App.java", 2, "java.lang.ArithmeticException: / by zero", {
      'Exception in thread "main" java.lang.ArithmeticException: / by zero', "\tat App.main(App.java:2)" } },
    { "typescript", "a.ts", 6, "ReferenceError: x is not defined", { "file://" .. real .. "/a.ts:6", "  x()", "  ^", "", "ReferenceError: x is not defined",
      "    at file://" .. real .. "/a.ts:6:3", "    at node:internal/main:1:1" } },
  }) do
    local ft, file, lnum, text, lines = case[1] --[[@as string]], case[2], case[3], case[4], case[5] --[[@as string[] ]]
    ran = ran + 1
    local items, first = output.errors(lines, ft, tree, tree)
    local item = first and items[first]
    local at = item and vim.fs.relpath(real --[[@as string]], vim.uv.fs_realpath(vim.api.nvim_buf_get_name(item.bufnr)) --[[@as string]])
    if not item or at ~= file or item.lnum ~= lnum or item.text ~= text then
      fail("errors " .. ft .. " " .. lnum, vim.inspect({ at = at, item = item }))
    end
  end
end
-- A language of your own.
do
  local tree = tmp .. "/own-language"
  local zig = assert(loadfile(root .. "/templates/languages/zig.example.lua"))()
  stub("zig", "echo 0.17.1")
  write(tree .. "/shop/build.zig", 'const exe = b.addExecutable(.{\n  .name = "my_shop",\n});')
  write(tree .. "/parts/build.zig", 'const lib = b.addLibrary(.{ .name = "parts" });')
  write(tree .. "/parts/run.sh", "")
  vim.uv.fs_chmod(tree .. "/parts/run.sh", 493)
  write(tree .. "/shop/src/main.zig", "")
  write(tree .. "/a.zig", "")
  own = { zig = zig, toy = { name = "Toy", install = { exe = "toy", link = "l" }, file = "toy {file}" } }
  local mocked, args = arguments.of, ""
  arguments.of = function() return args end
  local function ask(file, ft, kind)
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/" .. file))
    vim.bo.filetype = ft
    local plan
    if kind == "tests" then language.tests(assert(plans.context(0)), function(p) plan = p end) else plans.resolve(kind, 0, function(p) plan = p end) end
    return plan, function(s)
      return (s:gsub(vim.pesc(tmp .. "/cache/nvim/noethervim/run/") .. "%x+", OUT):gsub(vim.pesc(tree), "@"))
    end
  end
  for _, case in ipairs({
    { "a.zig", "zig", "file", "zig build-exe '@/a.zig' -femit-bin='CACHE/a' && 'CACHE/a'", "CACHE/a" },
    { "a.zig", "zig", "file", "zig build-exe '@/a.zig' -femit-bin='CACHE/a' && 'CACHE/a' -v", "CACHE/a", "-v" },
    { "a.zig", "zig", "project", "No Zig project here (looked for build.zig)." },
    { "a.zig", "zig", "tests", "zig test '@/a.zig'" },
    { "shop/src/main.zig", "zig", "file", "zig build run -- ", "@/shop/zig-out/bin/my_shop" },
    { "shop/src/main.zig", "zig", "project", "zig build run -- -v", "@/shop/zig-out/bin/my_shop", "-v" },
    { "parts/src/root.zig", "zig", "project", "zig build" },
    { "shop/src/main.zig", "zig", "tests", "zig build test" },
  }) do
    ran = ran + 1
    args = case[6] or ""
    local plan, plain = ask(case[1], case[2], case[3])
    if not plan or plain(plan.cmd or plan.error) ~= case[4] or plain(plan.program or "") ~= (case[5] or "") then
      fail("own language " .. case[1] .. " " .. case[3], vim.inspect(plan))
    end
  end
  args = ""
  ran = ran + 4
  if ask("a.zig", "zig", "tests").says ~= "zig test a.zig" then fail("own language", "what it says") end
  if language.all().Zig.toolchain().text ~= "Zig 0.17.1" then fail("own language", "toolchain") end
  if not language.on("zig") or language.on("nothing") or not vim.tbl_contains(language.filetypes(), "toy") then fail("own language", "on") end
  local items, first = output.errors({ tree .. "/a.zig:4:16: error: undeclared" }, "zig", tree, tree)
  if not first or items[first].lnum ~= 4 then fail("own language", "errors " .. vim.inspect(items)) end
  -- What cannot be used is named, and nothing else happens.
  local said, notify = {}, vim.notify
  vim.notify = function(text) said[#said + 1] = text end
  for i, case in ipairs({ { {}, "`name` is missing" }, { false, "return a table" }, { { name = "X" }, "`exe` and `link`" },
    { { name = "X", runs = "x" }, "no `runs`" }, { { name = "X", file = 3 }, "`file` has to be a string or a table or a function" },
    { { name = "X", install = zig.install, debugger = "gdb" }, "codelldb" },
    { { name = "X", install = zig.install, root = { 3 } }, "`root`" },
    { { name = "X", install = zig.install, "build.zig" }, "`build.zig` stands there without a field" },
    { { name = "X", install = { exe = "x", link = "l", version = { "x" } } }, "`install.version` has to be a string" },
    { { name = "X", install = zig.install, errors = "%q" }, "`errors` is not an 'errorformat': E376" } }) do
    ran = ran + 1
    own["bad" .. i] = case[1]
    if language.get("bad" .. i) or not (said[#said] or ""):find(case[2], 1, true) then fail("own language, wrong " .. i, tostring(said[#said])) end
  end
  own.oops = { name = "Oops", install = zig.install, file = function() error("mine") end }
  ran = ran + 2
  if not (ask("a.zig", "oops", "file").error or ""):find("lua/languages/oops.lua, `file`.*mine") then fail("own language", "an error in it") end
  -- What a function of yours gives, and what it gets wrong.
  local function gives(ft, kind, value, want, lang)
    ran = ran + 1
    own[ft] = vim.tbl_extend("force", { name = ft, install = zig.install, root = { "build.zig" }, [kind] = value }, lang or {})
    local plan, plain = ask("parts/src/root.zig", ft, kind)
    local got = plan and plain(plan.cmd and plan.cmd .. " in " .. plan.cwd or plan.error) or "nothing"
    if got ~= want then fail("own language, gives " .. ft, got) end
  end
  gives("seven", "file", function() return 7 end, "lua/languages/seven.lua, `file`: it gave a number, not a command or a table")
  gives("place", "project", { cmd = "zig", cwd = 12 }, "lua/languages/place.lua, `project`: `cwd` has to be a string")
  gives("typo", "project", { cmd = "zig", bulid = "zig" }, "lua/languages/typo.lua, `project`: there is no `bulid`")
  gives("empty", "project", "", "lua/languages/empty.lua, `project`: it is empty")
  gives("below", "project", { cmd = "zig", cwd = "src" }, "zig in @/parts/src")
  gives("noprog", "project", "{program}", "lua/languages/noprog.lua, `project`: `{program}` needs `program`, or `build` in `file`")
  gives("silent", "project", nil, "lua/languages/silent.lua does not say how to run this project.")
  gives("beside", "project", "./run.sh", "./run.sh in @/parts")
  gives("env", "project", "A=1 B='x y' ./run.sh", "A=1 B='x y' ./run.sh in @/parts")
  gives("gone", "project", "A=1 nowhere", "`nowhere` is not installed, or not on your PATH. gone: " .. zig.install.link)
  gives("shellown", "project", ". ./run.sh", ". ./run.sh in @/parts")
  -- A file with an interpreter runs, where only the tests are described.
  gives("lua", "file", nil, "'lua' '@/parts/src/root.zig' in @/parts/src", { tests = "busted" })
  for i, root_of in ipairs({ function() error("mine") end, function() return 3 end }) do
    ran = ran + 1
    own["root" .. i] = { name = "R", install = zig.install, root = root_of, file = "zig" }
    local before = #said
    local plan = ask("a.zig", "root" .. i, "file")
    if plan.cmd ~= "zig" or #said ~= before + 1 or not said[#said]:find("`root`", 1, true) then
      fail("own language, a wrong root " .. i, vim.inspect({ plan, said[#said] }))
    end
  end
  own.sameness = { name = "Go", install = zig.install }
  ran = ran + 1
  if language.all().Go ~= language.get("go") or not language.all()["Go (sameness)"] then fail("own language", "a name taken") end
  -- The card offers what it says, and nothing it does not.
  own.toy.start = nil
  local ok, checks = pcall(function()
    local all
    vim.cmd.edit(tree .. "/b.toy")
    vim.bo.filetype = "toy"
    stub("toy")
    require("noethervim.inspect.language_check").file(0, assert(language.get("toy")), function(c) all = c end)
    return all
  end)
  local ids = ok and table.concat(vim.tbl_map(function(c) return c.id end, checks), " ") or checks
  if not ok or ids:find("tests") or ids:find("debug") or not ids:find("run") then fail("own language, card", ids) end
  vim.notify, arguments.of = notify, mocked
  own = {}
end
-- NoetherVim's own files hold to the format, and the quiet ones are those
-- with no project.
do
  local load = require("noethervim.language.load")
  for ft in vim.spairs(load.ours()) do
    ran = ran + 1
    local file = require("noethervim.languages." .. ft)
    if type(file) == "string" then
      if type(require("noethervim.languages." .. file)) ~= "table" then fail("the file of " .. ft, "names " .. file) end
    else
      local why = load.wrong(file, true)
      if why then fail("the file of " .. ft, why) end
      if load.quiet(ft) ~= (file.root == nil) then fail("the file of " .. ft, "quiet or not") end
    end
  end
end
-- Your file over one of NoetherVim's.
do
  local tree, said, notify = tmp .. "/over", {}, vim.notify
  vim.notify = function(text) said[#said + 1] = text end
  write(tree .. "/go.mod", "module x") write(tree .. "/a.go", GOMAIN)
  write(tree .. "/js/package.json", "{}") write(tree .. "/js/a.ts", "")
  write(tree .. "/mk/Makefile", "test:\n\t./t\n") write(tree .. "/mk/a.c", "")
  local function at(file, ft)
    vim.cmd.edit(tree .. "/" .. file)
    vim.bo.filetype = ft
    return assert(plans.context(0))
  end
  local function plan_of(how, ...)
    local got
    how(..., function(plan) got = plan or false end)
    return got
  end
  local function check(name, ok, got)
    ran = ran + 1
    if not ok then fail("over ours, " .. name, vim.inspect(got)) end
  end
  local ours = assert(language.get("go"))
  own = { go = { tests = "gotestsum", learn = { { "Mine", "l" } }, place = function() return nil end } }
  local lang = assert(language.get("go"))
  check("the rest stays", lang.name == "Go" and lang.errors == ours.errors and lang.debugger == ours.debugger, lang)
  check("a table whole", #lang.learn == 1, lang.learn)
  check("nil leaves it", lang.place(tree .. "/a.go").state == "ok", lang.place(tree .. "/a.go"))
  local plan = plan_of(language.tests, at("a.go", "go"))
  check("all tests, and each", plan and plan.cmd == "gotestsum" and plan.each, plan)
  own = { c = { tests = "make mine" } }
  plan = plan_of(language.tests, at("mk/a.c", "c"))
  check("all tests, where there is no each", plan and plan.cmd == "make mine" and not plan.each, plan)
  plan = plan_of(language.tests, at("mk/a.c", "cpp"))
  check("the other filetype as it was", plan and plan.cmd == "make test", plan)
  own = { javascript = { file = "deno {file}" }, typescript = "javascript" }
  at("js/a.ts", "typescript")
  plans.resolve("file", 0, function(got) plan = got end)
  check("by the name of another", plan.error and plan.error:find("`deno`", 1, true), plan)
  own = { javascript = { file = "sh {file}" }, typescript = "javascript" }
  plans.resolve("file", 0, function(got) plan = got end)
  check("read again", plan.cmd and plan.cmd:find("^sh "), plan)
  own = { one = "two", two = "one" }
  check("a circle", not language.get("one") and #said == 1 and said[1]:find("two.lua is not used: it names `one`, which names it", 1, true), said)
  -- One that waits for another is right once that one is.
  said = {}
  own = { first = "second", second = { name = "Second" } }
  check("names one that is wrong", not language.get("first") and #said == 1 and said[1]:find("second.lua", 1, true), said)
  own.second = { name = "Second", install = { exe = "s", link = "l" } }
  check("and right again", (language.get("first") or {}).name == "Second", said)
  own = { first = "later" }
  language.get("first") language.get("first")
  check("said once", #said == 2, said)
  own.later = { name = "Later", install = { exe = "s", link = "l" } }
  check("there later", (language.get("first") or {}).name == "Later", said)
  -- Your tests, where NoetherVim's cannot run.
  write(tree .. "/bare/Makefile", "all:\n") write(tree .. "/bare/a.c", "")
  own = { c = { tests = "sh check.sh" } }
  local ctx = at("bare/a.c", "c")
  plan = nil
  language.tests(ctx, function(got) plan = got end, nil, "yours")
  check("your tests without NoetherVim's", language.ready("test") and plan and plan.cmd == "sh check.sh", plan)
  local card
  require("noethervim.inspect.language_check").file(0, assert(language.get("c")), function(c) card = c end)
  local line = vim.iter(card):find(function(c) return c.id == "tests" end)
  check("and the card says so", not line or line.state == "ok" and #line.keys == 1, line)
  -- What a function gives that is not one.
  own = { go = { place = function() return "x" end, top = function() return 3 end } }
  check("a place that is a word", language.get("go").place(tree .. "/a.go").state == "ok" and language.top(tree .. "/a.go", "go") ~= 3, nil)
  own = { near = { name = "Near", install = { exe = "s", link = "l" }, root = function() return "." end } }
  check("a relative root", language.own_root(tree .. "/mk/a.c", "near") == vim.fs.normalize(tree .. "/mk"), language.own_root(tree .. "/mk/a.c", "near"))
  own = { cpp = { tests = "make mine" } }
  check("its name is taken", vim.deep_equal({ "C/C++", "C/C++ (cpp)" }, vim.tbl_filter(function(name) return name:find("^C/") ~= nil end,
    vim.fn.sort(vim.tbl_keys(language.all())))), vim.tbl_keys(language.all()))
  own = { go = { nmae = "x" } }
  check("a mistake", language.get("go").name == "Go" and said[#said] == "lua/languages/go.lua is not used: there is no `nmae`.", said)
  own = { lua = { name = "Lua", install = { exe = "lua", link = "l" } } }
  check("a quiet one you describe", language.described("lua") and not language.described("ruby"), nil)
  own, vim.notify = {}, notify
end
-- A language without a server: the card begins the file for it.
do
  local plugins, rtp = require("noethervim.inspect.language_plugins"), vim.o.rtp
  local dir, user_dir = tmp .. "/begin", config.user_dir
  write(dir .. "/lsp/zls.lua", "return { filetypes = { 'zig', 'zir' } }")
  for _, name in ipairs({ "a", "b" }) do write(dir .. "/lsp/" .. name .. ".lua", 'return { filetypes = { "two" } }') end
  write(dir .. "/lsp/spell.lua", 'return { filetypes = { "zig", "2", "3", "4", "5", "6", "7", "8", "9" } }')
  vim.opt.rtp:append(dir)
  package.loaded["nvim-treesitter.parsers"] = { zig = {} }
  package.loaded["mason-lspconfig"] = { get_mappings = function() return { lspconfig_to_package = { zls = "zls" } } end }
  for ft, want in pairs({
    zig = { { "neovim/nvim-lspconfig", opts = { servers = { "zls" }, ensure_installed = { "zls" } } },
      { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "zig" } } } },
    two = {}, none = {},
  }) do
    ran = ran + 1
    local text = table.concat(plugins.lines(ft, ft), "\n")
    local got = assert(loadstring(text))()
    -- And without the comment signs, once the names are in.
    local all = loadstring((text:gsub("\n  %-%- {", "\n  {")))
    if not vim.deep_equal(got, want) or not all or #all() ~= 3 or (text:find("there are: a, b.", 1, true) ~= nil) ~= (ft == "two") then
      fail("begins lua/plugins for " .. ft, text)
    end
  end
  config.user_dir = function() return dir end
  ran = ran + 2
  local before = plugins.button("zig", "Zig")
  write(dir .. "/lua/plugins/zig.lua", "return {}")
  local after = plugins.button("zig", "Zig")
  if not before or before.does ~= "Set one up" or not before.open.lines then fail("the button for it", vim.inspect(before)) end
  if not after or after.does ~= "Open" or after.open.lines then fail("the button, with a file there", vim.inspect(after)) end
  -- A language nothing describes: its card begins the file, and the file is one.
  ran = ran + 4
  local first, read = unpack(plugins.begin("gleam"))
  if first.does ~= "Set one up" or first.open.path ~= vim.fs.normalize(dir .. "/lua/languages/gleam.lua") or read.help ~= "noethervim-own-language" then
    fail("the buttons for an unknown language", vim.inspect({ first, read }))
  end
  local begun = loadstring(table.concat(first.open.lines(), "\n"))
  own.gleam = begun and begun()
  if not language.get("gleam") or language.get("gleam").name ~= "gleam" then fail("the file it begins", vim.inspect(own.gleam)) end
  own.gleam = nil
  write(dir .. "/lua/languages/gleam.lua", "return {}")
  local open_one = plugins.begin("gleam")[1]
  if open_one.does ~= "Open" or open_one.open.lines then fail("the button, with a language file there", vim.inspect(open_one)) end
  vim.cmd.edit(tmp .. "/hello.gleam")
  vim.bo.filetype = "gleam"
  require("noethervim.inspect.language").language()
  local shown = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  if not shown:find("no setup for gleam", 1, true) or not shown:find("[Open]               lua/languages/gleam.lua", 1, true) then fail("its card", shown) end
  vim.cmd.close()
  -- Saved where there is no directory yet.
  ran = ran + 1
  local notify, eventignore, new = vim.notify, vim.o.eventignore, dir .. "/new/deep/a.lua"
  vim.notify, vim.o.eventignore = function() end, ""
  require("noethervim.inspect.language").open_file({ path = new, lines = function() return { "return {}" } end })
  local there = vim.uv.fs_stat(dir .. "/new")
  local saved, why = pcall(vim.cmd.write)
  if there or not saved or not vim.uv.fs_stat(new) then fail("a file begun in a new directory", tostring(why)) end
  vim.cmd("bwipeout!")
  vim.notify, vim.o.eventignore = notify, eventignore
  config.user_dir, vim.o.rtp = user_dir, rtp
  package.loaded["nvim-treesitter.parsers"], package.loaded["mason-lspconfig"] = nil, nil
end
-- `run` in lua/config.lua is for directories.
do
  local validate = require("noethervim.config.validate").validate_user_config
  for _, case in ipairs({ { { file = { python = "x" } }, "lua/languages/python.lua" }, { { project = { ["~/a"] = 3 } }, "expected a command" },
    { { project = { ["~/a"] = { cmd = "x" } } } }, { { file = { ["~/a"] = "x" } } } }) do
    ran = ran + 1
    local errors = validate({ run = case[1] })
    if #errors ~= (case[2] and 1 or 0) or case[2] and not errors[1]:find(case[2], 1, true) then fail("config run", vim.inspect(errors)) end
  end
end
-- What a file that returns nothing is: not no file.
do
  local dir, user_dir = tmp .. "/returns", config.user_dir
  config.user_dir = function() return dir end
  local config = read
  write(dir .. "/lua/languages/empty.lua", "local x = 1")
  ran = ran + 2
  if config.language("empty") ~= false then fail("a language file", "that returns nothing") end
  if config.language("none") ~= nil then fail("a language file", "that is not there") end
  config.user_dir = user_dir
end
-- A file above the repository is another project's.
do
  local tree = tmp .. "/above"
  for name, text in pairs({ ["package.json"] = "{}", ["pyproject.toml"] = "", ["Cargo.toml"] = "", ["go.mod"] = "module x",
    ["pom.xml"] = "", Makefile = "", ["repo/.git/HEAD"] = "", ["repo/src/a.txt"] = "" }) do write(tree .. "/" .. name, text) end
  for _, name in ipairs({ "javascript", "python", "rust", "go", "java", "c" }) do
    ran = ran + 2
    local root_of = function(path) return language.own_root(path, name) end
    if name ~= "java" and root_of(tree .. "/repo/src/a.txt") then fail("above the repository", name) end
    if root_of(tree .. "/a.txt") ~= tree then fail("beside the marker", name) end
  end
  ran = ran + 1
  if python.find(tree .. "/repo/src/a.txt").root then fail("above the repository", "the Python of it") end
end
-- What only a terminal reads is not part of a line.
do
  ran = ran + 1
  local got = output.plain("\27]9;4;1;50\27\\\27]0;t\7\27M\27[1ma.zig:4:16: \27[31merror:\27[0m x\r")
  if got ~= "a.zig:4:16: error: x" then fail("plain", got) end
end
-- What <F5> builds: what yours says, or what NoetherVim would.
do
  local tree = tmp .. "/debugged"
  write(tree .. "/a.c", "int main() {}")
  vim.cmd.edit(tree .. "/a.c")
  vim.bo.filetype = "c"
  local shared = require("noethervim.lib.shared.debug")
  for _, case in ipairs({ { "tcc -run", "^cc %-g" }, { function() return { cmd = "x", build = "mine", program = "p" } end, "^mine$" } }) do
    ran = ran + 1
    own = { c = { file = case[1] } }
    local plan, why
    coroutine.wrap(function() plan, why = shared.plan(assert(plans.context(0)), "build") end)()
    if not plan or not plan.build:find(case[2]) then fail("debugging with a command of yours", vim.inspect(plan or why)) end
  end
  -- Three who can say it: the nearest that says how to build.
  for _, case in ipairs({
    { "tcc -run", { cmd = "x", build = "mine", program = "p" }, "^mine$" },
    { { cmd = "x", build = "config", program = "p" }, { cmd = "x", build = "mine", program = "p" }, "^config$" },
    { "tcc -run", "tcc -run", "^cc %-g" },
    { "tcc -run", function() error("oops") end, "lua/languages/c.lua, `file`:.*oops" },
  }) do
    ran = ran + 1
    user, own = { file = { [tree] = case[1] } }, { c = { file = case[2] } }
    local plan, why
    coroutine.wrap(function() plan, why = shared.plan(assert(plans.context(0)), "build") end)()
    if not (plan and plan.build or why or ""):find(case[3]) then fail("debugging, nearest first", vim.inspect({ plan, why })) end
  end
  user, own = {}, { c = { file = function() return { cmd = "x", build = "mine", program = "p" } end } }
  -- And the card shows yours.
  ran = ran + 1
  local shown
  plans.resolve("file", 0, function(plan) shown = plan end)
  if not shown or shown.build ~= "mine" then fail("yours", vim.inspect(shown)) end
  own = {}
  -- A build that failed is read the way the language says.
  write(tree .. "/b.rs", "")
  shared.show_errors({ code = 1, signal = 0, stdout = "", stderr = "\27[1merror[E0425]: cannot find value\27[0m\n --> b.rs:4:20\n  |" }, tree, nil, "rust")
  ran = ran + 1
  local item = vim.iter(vim.fn.getqflist()):find(function(i) return i.valid == 1 end)
  if not item or item.lnum ~= 4 or vim.fs.basename(vim.api.nvim_buf_get_name(item.bufnr)) ~= "b.rs" then
    fail("the errors of a build", vim.inspect(vim.fn.getqflist()))
  end
  vim.cmd("cclose")
end
-- The name of one Vitest test.
do
  local function node(type, name, parent)
    return { data = function() return { type = type, name = name } end, parent = function() return parent end }
  end
  local group = node("namespace", "add (ints)", node("file", "a.test.ts"))
  ran = ran + 1
  local got = require("noethervim.lib.web_dev.test").vitest_pattern(node("test", "a + b", group))
  if got ~= [[^\s?add\s\(ints\)(?: >)?\sa\s\+\sb$]] then fail("vitest pattern", got) end
end
-- A test.each is one test in the file, and many in what the runner says.
do
  local web = require("noethervim.lib.web_dev.test")
  local function node(name)
    return { data = function() return { type = "test", name = name } end, parent = function() return nil end }
  end
  local function gather(titles, cases)
    local list, all, results = {}, {}, {}
    for _, title in ipairs(titles) do list[#list + 1] = { type = "test", path = "/a.test.ts", id = "/a.test.ts::" .. title } end
    for _, case in ipairs(cases) do
      local id = "/a.test.ts::" .. case[1]
      all[#all + 1] = { id = id, status = case[2], message = "no" }
      results[id] = { status = case[2], short = case[1], errors = case[2] == "failed" and { { message = "no", line = 3 } } or nil }
    end
    local i, tree = 0, {}
    function tree.iter() return function() i = i + 1 if list[i] then return i, list[i] end end end
    return web.gather(tree, results, all)
  end
  local function check(what, ok, got)
    ran = ran + 1
    if not ok then fail("test.each " .. what, vim.inspect(got)) end
  end
  local id = "/a.test.ts::%i%% of $a.b is %i"
  local good = gather({ "%i%% of $a.b is %i" }, { { "0% 0 of 4 is NaN", "passed" }, { "25% of 4 is 1", "passed" } })
  check("passes", good[id] and good[id].status == "passed" and vim.tbl_count(good) == 1, good)
  local bad = gather({ "%i%% of $a.b is %i", "adds up" },
    { { "0% of 4 is 0", "failed" }, { "25% of 4 is 1", "passed" }, { "adds up", "passed" } })
  check("fails", bad[id].status == "failed" and #bad[id].errors == 1 and bad[id].errors[1].line == 3
    and bad[id].errors[1].message == "0% of 4 is 0:\nno" and bad["/a.test.ts::adds up"].status == "passed", bad)
  local own = gather({ "%s works", "it works" }, { { "a works", "passed" }, { "it works", "failed" } })
  check("leaves the others", own["/a.test.ts::%s works"].status == "passed" and own["/a.test.ts::it works"].status == "failed", own)
  local same = gather({ "works" }, { { "works", "failed" }, { "works", "passed" } })
  check("with one title", same["/a.test.ts::works"].status == "failed", same)
  local pattern = web.vitest_pattern(node("%i%% of $a (x)"))
  check("pattern", pattern == [[^\s?.*.*\sof\s.*\s\(x\)$]], pattern)
end
-- A build the Java server could not read: said on the card, in its words.
do
  local tree = tmp .. "/unread"
  write(tree .. "/settings.gradle", "") write(tree .. "/build.gradle", "") write(tree .. "/gradlew", "")
  write(tree .. "/src/main/java/A.java", "class A {}")
  local java, ns = assert(language.get("java")), vim.api.nvim_create_namespace("unread")
  local top, buf = require("noethervim.languages.java.project").workspace(tree .. "/src/main/java/A.java"), vim.fn.bufadd(tree)
  ran = ran + 2
  if java.place(tree .. "/src/main/java/A.java").state ~= "ok" then fail("a build that was read", "not ok") end
  vim.diagnostic.set(ns, buf, { { lnum = 0, col = 0, source = "Java", message = "The supplied phased action failed.\nBUG!" },
    { lnum = 0, col = 0, source = "Java", message = "Can't use Java 27.0.1 and Gradle 9.7.1 to import Gradle project x." } })
  local place = java.place(tree .. "/src/main/java/A.java")
  if place.state ~= "missing" or not place.text:find("could not read the build. Can't use Java 27.0.1 and Gradle 9.7.1$") then
    fail("a build that was not read", vim.inspect({ place, top }))
  end
  vim.diagnostic.reset(ns)
end
-- pytest is asked for only where the tests are written for it.
do
  for i, case in ipairs({
    { { ["tests/test_b.py"] = "import unittest\n" }, false },
    { { ["tests/test_b.py"] = "from unittest import TestCase\n" }, false },
    { { ["tests/test_b.py"] = "def test_b(): pass\n" }, true },
    { { [".venv/lib/python3.12/site-packages/test_x.py"] = "import unittest\n" }, true },
    { { ["manage.py"] = "'DJANGO_SETTINGS_MODULE', 'x.y'" }, false },
  }) do
    ran = ran + 1
    local tree = tmp .. "/pytest/" .. i
    write(tree .. "/pyproject.toml", "") write(tree .. "/.venv/bin/python", "") write(tree .. "/a.py", "")
    for path, text in pairs(case[1]) do write(tree .. "/" .. path, text) end
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/a.py"))
    vim.bo.filetype = "python"
    local why = language.get("python").ready("test", assert(plans.context(0)))
    if (why ~= nil) ~= case[2] then fail("asks for pytest " .. i, tostring(why)) end
  end
end
-- Tests the project runs itself, all at once.
do
  local N = "const test = require('node:test')"
  for i, case in ipairs({
    { { ["package.json"] = '{"scripts":{"test":"node --test"}}' }, "a.js", "npm test" },
    { { ["package.json"] = '{"scripts":{"test":"mocha"}}', ["pnpm-lock.yaml"] = "", ["node_modules/mocha/package.json"] = "{}" }, "a.js", "pnpm test" },
    { { ["package.json"] = '{"scripts":{"test":"echo \\"Error: no test specified\\" && exit 1"}}' }, "a.js", nil },
    { { ["package.json"] = "{}", ["a.test.js"] = N }, "a.test.js", "node --test" },
    { { ["package.json"] = "{}" }, "a.js", nil },
    { { ["package.json"] = '{"scripts":{"test":"vitest"}}', ["node_modules/.bin/vitest"] = "" }, "a.js", nil },
    { { ["package.json"] = '{"workspaces":["p/*"],"scripts":{"test":"node --test"}}', ["p/a/package.json"] = "{}" }, "p/a/a.js", "npm test" },
    { { Makefile = "test: shop\n\t./t\n" }, "a.c", "make test" },
    { { Makefile = "all:\n\ncheck:\n\t./t\n" }, "a.c", "make check" },
    { { Makefile = "test = 3\ntests:\n" }, "a.c", nil },
    { { Makefile = "test:\n", ["CMakeLists.txt"] = "project(x)" }, "a.c", nil },
    { { ["a.py"] = "" }, "a.py", nil },
    -- CTest: plain programs all at once, a framework's one by one, and
    -- nothing known of a project that is not configured.
    { vim.tbl_extend("force", { ["CMakeLists.txt"] = "project(x)", ["build/CTestTestfile.cmake"] = "add_test(a a)",
      ["a.c"] = "int main(void) {}" }, cmake_reply({ a = { "a.c" } })), "a.c",
      "cmake --build 'TREE/build' --parallel && ctest --test-dir 'TREE/build' --output-on-failure" },
    { vim.tbl_extend("force", { ["CMakeLists.txt"] = "project(x)", ["build/CTestTestfile.cmake"] = "add_test(a a)",
      ["a.cpp"] = "#include <gtest/gtest.h>" }, cmake_reply({ a = { "a.cpp" } })), "a.cpp", nil },
    -- Another package's Vitest, which npm puts at the top, is not this one's.
    { { ["package.json"] = '{"workspaces":["p/*"]}', ["node_modules/.bin/vitest"] = "",
      ["p/a/package.json"] = '{"scripts":{"test":"node --test"}}' }, "p/a/a.js", "npm test" },
    -- Of several build systems one is used for everything.
    { { ["meson.build"] = "project('x', 'c')", Makefile = "test:\n\tninja\n" }, "a.c",
      "meson setup 'build' && meson test -C 'build' --print-errorlogs" },
    { { ["meson.build"] = "project('x', 'c')" }, "a.c", "meson setup 'build' && meson test -C 'build' --print-errorlogs" },
  }) do
    ran = ran + 1
    local tree = tmp .. "/own/" .. i
    for path, text in pairs(case[1]) do write(tree .. "/" .. path, text) end
    if not case[1][case[2]] then write(tree .. "/" .. case[2], "") end
    -- Older than the CMake reply beside it, whatever order they were made in.
    if case[1]["CMakeLists.txt"] then vim.uv.fs_utime(tree .. "/CMakeLists.txt", 1, 1) end
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/" .. case[2]))
    vim.bo.filetype = vim.filetype.match({ buf = 0 })
    local ctx = assert(plans.context(0))
    local plan, answers = nil, 0
    require("noethervim.language").tests(ctx, function(p) plan, answers = p, answers + 1 end, true)
    if answers ~= 1 then fail("own tests " .. i, answers .. " answers") end
    if (plan and plan.cmd:gsub(vim.pesc(tree), "TREE") or nil) ~= case[3] then fail("own tests " .. i, "wanted " .. tostring(case[3]) .. ", got " .. vim.inspect(plan)) end
  end
end
-- Arguments belong to a program, whichever file asks for them.
do
  local tree, mocked = tmp .. "/args", arguments.of
  arguments.of = kept_args
  write(tree .. "/go.mod", "module x")
  for _, name in ipairs({ "one", "two" }) do write(tree .. "/cmd/" .. name .. "/main.go", "package main\nfunc main() {}\n") end
  write(tree .. "/lib/lib.go", "package lib\n")
  write(tree .. "/../alone.py", "")
  user = {}
  local asked, picks, offered = {}, 0, {}
  local function give(file, text)
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/" .. file))
    vim.bo.filetype = vim.filetype.match({ buf = 0 })
    local input, select = vim.ui.input, vim.ui.select
    vim.ui.input = function(opts, done) asked[#asked + 1] = opts.prompt .. opts.default done(text) end
    vim.ui.select = function(items, opts, done)
      picks = picks + 1
      if opts.prompt:find("^Arguments") then vim.list_extend(offered, vim.tbl_map(opts.format_item, items)) end
      done(items[2])
    end
    local notify = vim.notify
    vim.notify = function() end
    run.ask_args(0)
    vim.ui.input, vim.ui.select, vim.notify = input, select, notify
  end
  local function command(file, kind)
    vim.cmd.edit(vim.fn.fnameescape(tree .. "/" .. file))
    vim.bo.filetype = vim.filetype.match({ buf = 0 })
    return run.command(kind, 0)
  end
  give("cmd/one/main.go", "-a")
  give("lib/lib.go", "-b")
  give("cmd/two/main.go", "-c")
  give("../alone.py", "-d")
  -- A file that is one program in a project that runs another: asked which.
  write(tree .. "/site/manage.py", "os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')\n")
  write(tree .. "/site/pyproject.toml", "[project]\nname = 's'\n")
  write(tree .. "/site/shop/models.py", "")
  write(tree .. "/js/package.json", '{"scripts":{"start":"node main.js"}}')
  write(tree .. "/js/order.js", "")
  for _, file in ipairs({ "site/shop/models.py", "js/order.js" }) do give(file, "9") end
  -- Two commands of yours are two programs as well.
  own = { lua = { name = "Lua", install = { exe = "lua", link = "l" }, root = { ".git" }, file = "lua -x {file}", project = "make serve" } }
  write(tree .. "/.git/HEAD", "")
  write(tree .. "/mine.lua", "")
  offered[#offered + 1] = "yours"
  give("mine.lua", "-z")
  local mine = { command("mine.lua", "file"), (command("mine.lua", "project")) }
  own = {}
  for _, case in ipairs({
    { #mine, 2 },
    { tostring(mine[1]):find("-z", 1, true) ~= nil, true },
    { mine[2], "make serve" },
    { table.concat(asked, "|"), "Arguments for one: |Arguments for two: |Arguments for two: -b|Arguments for alone.py: "
      .. "|Arguments for models.py: |Arguments for order.js: |Arguments for mine.lua: " },
    { picks, 4 },
    { table.concat(offered, "|"), "runserver   (`\\rp`)|models.py   (`\\rf`)|start   (`\\rp`)|order.js   (`\\rf`)|yours|project   (`\\rp`)|mine.lua   (`\\rf`)" },
    { command("cmd/one/main.go", "file"), "go run './cmd/one' -a" },
    { command("cmd/two/main.go", "file"), "go run './cmd/two' -c" },
    { command("../alone.py", "file"):gsub(".* ", ""), "-d" },
  }) do
    ran = ran + 1
    if case[1] ~= case[2] then fail("arguments of a program", ("wanted %s, got %s"):format(case[2], case[1])) end
  end
  arguments.of = mocked
end
-- The program picked is asked for once in a project, and a stray file's is its own.
do
  local run, asked = require("noethervim.run"), 0
  vim.ui.select = function(items, _, on_choice) asked = asked + 1 on_choice(items[#items]) end
  vim.notify = function() end
  local function ctx(path) return { path = path, dir = vim.fs.dirname(path), ft = "c", args = "", text = function() return "" end } end
  local function pick(c, own, ...)
    local got
    run.pick(c, { prompt = "?", own = own, items = vim.tbl_map(function(l) return { label = l, plan = {} } end, { ... }) },
      function(item) got = item.label end)
    return got
  end
  write(tmp .. "/pick/CMakeLists.txt", "project(x)\n")
  for _, f in ipairs({ "a.c", "b.c", "stray.c" }) do write(tmp .. "/pick/" .. f) end
  local a, b, stray = ctx(tmp .. "/pick/a.c"), ctx(tmp .. "/pick/b.c"), ctx(tmp .. "/pick/stray.c")
  for _, case in ipairs({
    { "asks at first", function() return pick(a, nil, "one", "two") end, "two", 1 },
    { "then no more", function() return pick(b, nil, "two", "three") end, "two", 1 },
    { "not for a file of its own", function() return pick(stray, true, "two", "alone") end, "alone", 2 },
    { "asks when it is not there", function() return pick(b, nil, "three", "four") end, "four", 3 },
    { "asks again when told to", function() run.forget(a) return pick(a, nil, "one", "four") end, "one", 4 },
  }) do
    ran = ran + 1
    local got = case[2]()
    if got ~= case[3] or asked ~= case[4] then fail("pick: " .. case[1], vim.inspect({ got, asked })) end
  end
end
-- Where a file's tests go.
do
  local P = tmp .. "/tests-of/"
  write(P .. "py/pyproject.toml") write(P .. "src/pyproject.toml") write(P .. "src/src/pkg/__init__.py")
  write(P .. "deep/pyproject.toml") write(P .. "deep/tests/unit/test_a.py")
  write(P .. "go/go.mod", "module x\n") write(P .. "rs/Cargo.toml", "[package]\n")
  for _, case in ipairs({
    { "python", "py/order.py", "def total(x): pass\n", "py/test_order.py", "from order import total" },
    { "python", "py/main.py", "def main(): pass\n", "py/test_main.py", "def test_main():" },
    { "python", "src/src/pkg/a.py", "def f(): pass\n", "src/tests/test_a.py", "from pkg.a import f" },
    { "python", "py/test_order.py", "" },
    { "python", "deep/a.py", "def f(): pass\n", "deep/tests/unit/test_a.py" },
    { "python", "deep/b.py", "class Bee:\n    pass\n", "deep/tests/test_b.py", "from b import Bee" },
    { "go", "go/a.go", "package a\n\nfunc Sum() {}\n", "go/a_test.go", "package a" },
    { "go", "go/a_test.go", "package a\n" },
    { "rust", "rs/src/lib.rs", "pub fn sum() {}\n", "rs/src/lib.rs", "" },
    { "rust", "rs/src/b.rs", "#[test]\nfn a() {}\n" },
    { "java", "j/src/main/java/a/B.java", "package a.b;\n", "j/src/test/java/a/BTest.java", "package a.b;" },
    { "java", "B.java", "class B {}\n" },
  }) do
    ran = ran + 1
    write(P .. case[2], case[3])
    local path = P .. case[2]
    local got = require("noethervim.language").get(case[1]).test_file({ path = path, dir = vim.fs.dirname(path), ft = case[1],
      root = language.own_root(path, case[1]),
      args = "", text = function() return case[3] end })
    if (got and got.path) ~= (case[4] and P .. case[4]) or got and got.lines[1] ~= case[5] then
      fail("tests of " .. case[2], vim.inspect(got))
    end
  end
end
-- Which Java it is, by what each vendor prints.
for out, want in pairs({ ['openjdk version "25.0.1" 2025-10-21'] = 25, ['java version "1.8.0_402"'] = 8,
  ['openjdk version "26-ea"'] = 26, ["no such thing"] = false }) do
  ran = ran + 1
  local got = require("noethervim.languages.java.project").major(out)
  if (got or false) ~= want then fail("java " .. out, tostring(got)) end
end
-- A search upward ends at the repository, whether or not it has the marker.
do
  ran = ran + 1
  for _, name in ipairs({ "CMakeLists.txt", "repo/.git/HEAD", "repo/a/CMakeLists.txt", "repo/a/b/CMakeLists.txt" }) do write(tmp .. "/climb/" .. name, "project(x)") end
  local found = {}
  for dir in project.climb(tmp .. "/climb/repo/a/b/c.c", { "CMakeLists.txt" }) do found[#found + 1] = vim.fs.relpath(tmp .. "/climb", dir) end
  if table.concat(found, " ") ~= "repo/a/b repo/a" then fail("climb", vim.inspect(found)) end
end
-- Where a dev server answers, from what it prints.
for line, want in pairs({
  ["  \27[32m➜\27[39m  Local:   \27[36mhttp://localhost:\27[1m5174\27[22m/\27[39m"] = "http://localhost:5174",
  ["ready on http://127.0.0.1:8080/app"] = "http://127.0.0.1:8080",
  ["see https://vite.dev/guide/"] = false,
}) do
  ran = ran + 1
  local got = output.address_in({ "", line })
  if (got or false) ~= want then fail("address in " .. line, tostring(got)) end
end
-- Node's step off the last line stays in the file, and only JavaScript's.
do
  write(tmp .. "/end.js", "a()\nb()\n")
  vim.cmd.edit(tmp .. "/end.js")
  local dap = { listeners = { before = { stackTrace = {} } } }
  require("noethervim.lib.web_dev.debug").keep_inside(dap)
  for kind, want in pairs({ ["pwa-node"] = 2, codelldb = 5 }) do
    ran = ran + 1
    local response = { stackFrames = { { line = 5, column = 61, source = { path = vim.api.nvim_buf_get_name(0) } }, { line = 9 } } }
    dap.listeners.before.stackTrace["noethervim_js_end"]({ config = { type = kind } }, nil, response)
    if response.stackFrames[1].line ~= want then fail("the end of a file, " .. kind, response.stackFrames[1].line) end
  end
  vim.cmd.bwipeout()
end
-- From a test file to the code it tests: false when that is not there, nil
-- when it is no test file.
do
  for _, f in ipairs({ "pyp/pyproject.toml", "pyp/src/a/order.py", "pyp/.venv/order.py", "pyp/tests/test_order.py", "gop/go.mod",
    "gop/a.go", "gop/a_test.go", "web/src/a.tsx", "web/src/__tests__/a.test.tsx", "jav/src/main/java/s/A.java",
    "jav/src/test/java/s/ATest.java", "rus/Cargo.toml", "rus/src/lib.rs", "rus/tests/all.rs",
    "cpp/lib/order.cpp", "cpp/tests/order_test.cpp" }) do write(tmp .. "/back/" .. f) end
  write(tmp .. "/back/cpp/CMakeLists.txt", "project(x)\n")
  for _, case in ipairs({ { "python", "pyp/tests/test_order.py", "pyp/src/a/order.py" }, { "python", "pyp/tests/test_gone.py", false },
    { "python", "pyp/src/a/order.py" }, { "go", "gop/a_test.go", "gop/a.go" }, { "go", "gop/a.go" },
    { "typescriptreact", "web/src/__tests__/a.test.tsx", "web/src/a.tsx" }, { "java", "jav/src/test/java/s/ATest.java", "jav/src/main/java/s/A.java" },
    { "rust", "rus/tests/all.rs", "rus/src/lib.rs" }, { "rust", "rus/src/lib.rs" }, { "cpp", "cpp/tests/order_test.cpp", "cpp/lib/order.cpp" } }) do
    ran = ran + 1
    local path = vim.fs.normalize(vim.uv.fs_realpath(tmp) .. "/back/" .. case[2])
    local got = require("noethervim.language").get(case[1]).code_file({ path = path, dir = vim.fs.dirname(path), ft = case[1],
      root = language.own_root(path, case[1]),
      args = "", text = function() return "" end })
    local want = case[3] and vim.fs.normalize(vim.uv.fs_realpath(tmp) .. "/back/" .. case[3]) or case[3]
    if got ~= want then fail("the code of " .. case[2], vim.inspect(got)) end
  end
end
-- rust-analyzer that rustup has and PATH has not is not one to install again.
do
  local bin, path, cargo = tmp .. "/rustup-only", vim.env.PATH, vim.env.CARGO_HOME
  write(bin .. "/rustup", "#!/bin/sh\necho /opt/toolchain/bin/rust-analyzer\n")
  vim.fn.setfperm(bin .. "/rustup", "rwxr-xr-x")
  vim.env.PATH, vim.env.CARGO_HOME = bin .. ":/bin", tmp .. "/none"
  local check = language.get("rust").server() or {}
  vim.env.PATH, vim.env.CARGO_HOME = path, cargo
  ran = ran + 1
  if check.cmd or not (check.text or ""):find("Add /opt/toolchain/bin to PATH", 1, true) then fail("rust-analyzer off PATH", vim.inspect(check)) end
end
-- A key in a message is the one you press.
for _, case in ipairs({ { "\\", "<space>", "`\\dT` <Space>cl <F5>" }, { " ", "|", "`<Space>dT` |cl <F5>" } }) do
  ran = ran + 1
  vim.g.mapleader = case[1]
  local util = require("noethervim.util")
  local before = util.search_leader
  util.search_leader = case[2]
  local got = util.shown("`<Leader>dT` <SearchLeader>cl <F5>")
  if got ~= case[3] then fail("shown", got) end
  -- The catalog spells it `<leader>`.
  if util.shown("<leader>rf") ~= util.key(case[1] .. "rf") or util.key("\\rf") ~= "\\rf" then fail("key", util.shown("<leader>rf")) end
  util.search_leader = before
end
-- What a project is called, and the whole it is in.
do
  local function place(ft, file) local c = require("noethervim.language").get(ft).place(tmp .. file) return c.project or c.text end
  write(tmp .. "/uvw/pyproject.toml", '[project]\nname = "shop-all"\n\n[tool.uv.workspace]\nmembers = ["packages/*"]\n')
  write(tmp .. "/uvw/packages/pricing/pyproject.toml", '[project]\nname = "pricing"\n')
  write(tmp .. "/uvw/packages/pricing/a.py")
  write(tmp .. "/crates/Cargo.toml", '[workspace]\nmembers = ["one"]\n')
  write(tmp .. "/crates/one/Cargo.toml", '[package]\nname = "one"\n')
  write(tmp .. "/npmw/package.json", '{ "name": "all", "workspaces": ["a"] }')
  write(tmp .. "/npmw/a/package.json", '{ "name": "@all/a" }')
  for _, case in ipairs({
    { "python", "/uvw/packages/pricing/a.py", "pricing, in the workspace shop-all" },
    { "rust", "/crates/one/src/lib.rs", "the package one, in the workspace crates" },
    { "typescript", "/npmw/a/x.ts", "@all/a, in the workspace all (npm)" },
  }) do
    ran = ran + 1
    local got = place(case[1], case[2])
    if got ~= case[3] then fail("called: " .. case[2], tostring(got)) end
  end
  -- A member that says nothing of uv is uv's all the same.
  ran = ran + 1
  local add = language.get("python").library(tmp .. "/uvw/packages/pricing/a.py").type
  if add ~= "uv add " then fail("library of a uv member", add) end
end
-- What the card says first, and what it offers.
do
  local card = require("noethervim.inspect.language")
  local go = require("noethervim.language").get("go")
  local function bundle(name, state, optional)
    return { key = (name == "go" and "languages." or "tools.") .. name, name = name, desc = "does " .. name, state = state, optional = optional }
  end
  local server = { id = "server", state = "waiting", text = "no language server" }
  local keys = { id = "run", state = "ok", text = "ready", keys = { { "<F5>", "start", "go" } } }
  for _, case in ipairs({
    { "all there", { keys, { id = "bundles", state = "ok", text = "", list = { bundle("go", "on"), bundle("test", "on") } } },
      "Everything is in place", { "urn on" }, { "✓ run", "<F5>" } },
    { "its bundle off", { server, { id = "bundles", state = "ok", text = "", list = { bundle("go", "off"), bundle("test", "off"), bundle("repl", "off", true) } } },
      "Go is not turned on", { "no language server" }, { "turn on 2 bundles: go, testing.", "○ go           [Turn on]  does go", "does test", "· repl", "does repl (optional)" } },
    { "one of them off", { { id = "bundles", state = "ok", text = "", list = { bundle("go", "on"), bundle("test", "off") } } },
      "Everything is in place", { "turn on 1", "○ test" }, { "· test", "[Turn on]  does test (optional)" } },
    { "just turned on", { server, { id = "bundles", state = "ok", text = "", list = { bundle("go", "restart"), bundle("test", "off") } } },
      "Restart Neovim to load what you turned on", { "does go", "no language server" }, { "does test" } },
    { "only the optional one off", { { id = "bundles", state = "ok", text = "", list = { bundle("go", "on"), bundle("repl", "off", true) } } },
      "Everything is in place", {}, { "does repl (optional)" } },
    { "something missing", { keys, { id = "tests", state = "missing", text = "no pytest", cmd = "get it" } },
      "Everything is in place, except: tests", { "Missing", "✗" }, { "· tests", "no pytest", "[Run]  get it", "✓ run", "<F5>" } },
    { "in no project", { keys, { id = "project", state = "note", outside = true, text = "no module" }, { id = "tests", state = "note", text = "need a module" } },
      "This file runs by itself", { "Everything", "Missing" }, { "· tests", "· project" } },
    { "in no project, and something missing", { { id = "server", state = "missing", text = "gone" }, { id = "project", state = "note", outside = true, text = "no module" } },
      "Missing: server", { "by itself" }, {} },
    { "buttons", { { id = "project", state = "ok", text = "`x`", buttons = { { type = "go get " } } },
      { id = "tests", state = "ok", text = "ready", keys = { { "<F7>", "all" } }, buttons = { { does = "Write a test", what = "in a_test.go", open = { path = "/a_test.go" } } } } },
      "Everything is in place", { "`" }, { "[Add a library]  go get ...", "[Write a test]  in a_test.go" } },
    { "a command in the text and on the button", { { id = "tests", state = "missing", text = "pytest is not installed in .venv: `get it`", cmd = "get it" },
      { id = "environment", state = "missing", text = "None yet. Create it with `make it`.", cmd = "make it" } },
      "Missing: environment", { ": get it", "Create it with" }, { "pytest is not installed in .venv", "None yet.", "[Run]  get it", "[Run]  make it" } },
    { "one part for the two run keys", { keys, { id = "run project", state = "ok", text = "ready", keys = { { "<F6>", "all of it" } } } },
      "Everything is in place", { "run project" }, { "✓ run", "<F5>", "<F6>" } },
  }) do
    ran = ran + 1
    table.insert(case[2], 1, { id = "toolchain", state = "ok", text = "Go 1" })
    local lines = vim.tbl_map(function(l) return l.text end, card.render(case[2], assert(go), vim.api.nvim_get_current_buf(), function() end))
    local text, wrong = table.concat(lines, "\n"), nil
    if not lines[2]:find(case[3], 1, true) then wrong = "begins with " .. lines[2] end
    for _, no in ipairs(case[4]) do if text:find(no, 1, true) then wrong = "says " .. no end end
    for _, yes in ipairs(case[5] or {}) do if not text:find(yes, 1, true) then wrong = "does not say " .. yes end end
    if wrong then fail("card: " .. case[1], wrong .. "\n" .. text) end
  end
end
-- Java's tests are only looked for where Java is built: neotest asks nobody
-- else about a directory an adapter takes.
do
  local java, tree = require("noethervim.languages.java.project"), tmp .. "/whose"
  write(tree .. "/python/main.py", "")
  write(tree .. "/several/app/pom.xml", "")
  write(tree .. "/hidden/node_modules/x/pom.xml", "")
  write(tree .. "/hidden/.cache/pom.xml", "")
  for dir, want in pairs({ python = false, several = true, hidden = false }) do
    ran = ran + 1
    if java.below(tree .. "/" .. dir) ~= want then fail("a Java build below " .. dir, tostring(not want)) end
  end
end
-- Paths with a shell's characters, and tests that need nothing.
do
  local py, dir = require("noethervim.languages.python.project"), tmp .. "/o'brien x"
  write(dir .. "/pyproject.toml", '[project]\nname = "a"\nversion = "1"\n')
  write(dir .. "/run", "")
  vim.uv.fs_chmod(dir .. "/run", 493)
  write(dir .. "/test_a.py", "import unittest\n")
  own = { quote = { name = "Quote", install = { exe = "x", link = "l" }, file = vim.fn.shellescape(dir .. "/run") .. " {file}" },
    unquote = { name = "Unquote", install = { exe = "x", link = "l" }, file = vim.fn.shellescape(dir .. "/none") .. " {file}" } }
  for ft, want in pairs({ quote = false, unquote = dir .. "/none" }) do
    ran = ran + 1
    vim.cmd.edit(vim.fn.fnameescape(dir .. "/a." .. ft))
    vim.bo.filetype = ft
    local plan
    plans.resolve("file", 0, function(p) plan = p end)
    if not want and not plan.cmd or want and not (plan.error or ""):find(want, 1, true) then fail("an apostrophe in a command", vim.inspect(plan)) end
  end
  ran = ran + 3
  local add = py.add_command({ exe = dir .. "/.venv/bin/python", root = dir }, "pytest")
  if add ~= vim.fn.shellescape(dir .. "/.venv/bin/python") .. " -m pip install pytest" then fail("installing, by a path with a space", add) end
  stub("uv", "echo uv 1")
  local function why()
    return (language.get("python").ready("test", { path = dir .. "/test_a.py", root = dir, dir = dir, text = function() return "import unittest\n" end }))
  end
  local bare = why()
  if bare then fail("unittest without an environment", bare) end
  write(dir .. "/pyproject.toml", '[project]\nname = "a"\nversion = "1"\ndependencies = [\n  "requests",\n]\n[tool.uv]\n')
  if not (why() or ""):find("no environment yet", 1, true) then fail("unittest, with packages to install", tostring(why())) end
  own = {}
end
-- `languages`, which is gone, takes what an old configuration puts there.
do
  ran = ran + 1
  local notify, said = vim.notify, {}
  vim.notify = function(text) said[#said + 1] = text end
  local old = require("noethervim.run").languages
  local ok = pcall(function()
    old.lua = { file = "x" }
    old.python.file = "y"
  end)
  vim.notify = notify
  if not ok or #said ~= 1 or not said[1]:find("lua/languages/<filetype>.lua", 1, true) then fail("run.languages", vim.inspect(said)) end
end
-- The parser the tests of a language are read with.
do
  ran = ran + 2
  local why, parser = language.parser("nosuch")
  if why ~= "finding tests needs the treesitter parser for nosuch" or parser ~= "nosuch" then fail("a parser", tostring(why)) end
  if language.parser("lua") then fail("a parser", "Neovim has Lua's") end
end
-- What became of a tool that is not there.
do
  local mason, servers, notice = require("noethervim.util.mason_install"), require("noethervim.inspect.servers"), require("noethervim.util.notice")
  local asked, seen = mason.servers, notice.seen
  ran = ran + 4
  mason.servers = { ts_ls = true }
  if not vim.deep_equal(servers.wanted({ "biome", "ts_ls" }), { "ts_ls" }) then fail("wanted servers", "a choice is named") end
  if not vim.deep_equal(servers.wanted({ "zls" }), { "zls" }) then fail("wanted servers", "one of yours is not named") end
  notice.seen = function(id) return id == "install-failed:ruff" end
  if not mason.failed("ruff") or mason.failed("gopls") then fail("a failed install", "") end
  notice.seen = function(id) return id == "install-failed:Mason's list of tools" end
  if not mason.failed("gopls") then fail("a failed install", "without Mason's list") end
  mason.servers, notice.seen = asked, seen
end
-- An open card keeps asking whether what it shows is ready, and asking for a
-- debugger begins to install it: so only for what is turned on.
do
  local card, check = require("noethervim.inspect.language"), require("noethervim.inspect.language_check")
  local meta, language = require("noethervim.catalog.meta"), require("noethervim.language")
  local enabled, ready, file = meta.enabled, language.ready, check.file
  check.file = function() end
  for _, case in ipairs({
    { "nothing on", {}, "" },
    { "testing on", { ["tools.test"] = true }, "test" },
    { "both on", { ["tools.test"] = true, ["tools.debug"] = true }, "debug test" },
  }) do
    ran = ran + 1
    local asked = {}
    meta.enabled = function() return case[2] end
    language.ready = function(kind) asked[kind] = true end
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, tmp .. "/open/card.rs")
    card.open_card(assert(language.get("rust")), buf)
    vim.api.nvim_buf_delete(buf, { force = true })
    local kinds = vim.tbl_keys(asked)
    table.sort(kinds)
    if table.concat(kinds, " ") ~= case[3] then fail("an open card asks about: " .. case[1], table.concat(kinds, " ")) end
  end
  meta.enabled, language.ready, check.file = enabled, ready, file
end
-- The end of a path says what it is; and the key for more is the one you have
-- hover on.
do
  local card = require("noethervim.inspect.language")
  local function check(name, got, want)
    ran = ran + 1
    if got ~= want then fail(name, vim.inspect(got)) end
  end
  for _, case in ipairs({
    { "what fits stays", "go run .", 20, "go run ." },
    { "a path loses its start", "~/.local/share/mise/installs/python/3.12/bin/python3 -u tmp.py", 33, "…/3.12/bin/python3 -u tmp.py" },
    { "the longest path first", "/opt/a/tool --dir /home/me/some/long/place", 30, "/opt/a/tool --dir …/long/place" },
    { "no path to cut", "cargo run --release --features one,two", 20, "cargo run --release…" },
  }) do
    check("fit: " .. case[1], card.fit(case[2], case[3]), case[4])
  end
  local buf = vim.api.nvim_create_buf(false, true)
  local hover = vim.lsp.buf.hover
  for _, case in ipairs({
    { "nothing moved", {}, {}, "K" },
    { "K is something else, and nothing hovers", { K = "gk" }, {}, "K" },
    { "hover is on L too", { L = hover }, {}, "K" },
    { "hover moved to L, by what it says", { K = "gk", L = { function() end, "hover" } }, {}, "L" },
    { "by what it is, over what it says", { K = "gk", gh = hover, L = { function() end, "hover docs" } }, {}, "gh" },
    { "the debugger's hover is another", { K = "gk", ["\\dh"] = { function() end, "debug hover" } }, {}, "K" },
    { "hover on K by a server", { K = "gk" }, { K = hover }, "K" },
    { "hover on L by a server", { K = "gk" }, { L = hover }, "L" },
  }) do
    for at, maps in pairs({ [case[2]] = false, [case[3]] = buf }) do
      for lhs, to in pairs(at) do
        local does, desc = to, nil
        if type(to) == "table" then does, desc = to[1], to[2] end
        vim.keymap.set("n", lhs, does, { buf = maps or nil, desc = desc })
      end
    end
    check("more_key: " .. case[1], card.more_key(buf), case[4])
    for lhs in pairs(case[2]) do vim.keymap.del("n", lhs) end
    for lhs in pairs(case[3]) do vim.keymap.del("n", lhs, { buf = buf }) end
  end
end
-- Opening a Python file asks no Python whether it is a provider, and leaves
-- the question open for a plugin that needs the answer.
do
  -- Stands where Neovim's own script does: after NoetherVim's, before `after`.
  write(tmp .. "/rt/ftplugin/python.lua", "vim.g.would_ask = vim.g.loaded_python3_provider == nil")
  vim.opt.rtp:append(tmp .. "/rt")
  vim.opt.rtp:append(root .. "/after")
  local function open(host)
    vim.g.loaded_python3_provider, vim.g.python3_host_prog = nil, host
    vim.cmd("runtime! ftplugin/python.lua")
    return vim.g.would_ask, vim.g.loaded_python3_provider
  end
  for _, case in ipairs({ { "no host set", nil, false }, { "a host set", "/usr/bin/python3", true } }) do
    ran = ran + 1
    local asked, left = open(case[2])
    if asked ~= case[3] or left ~= nil then
      fail("python provider: " .. case[1], ("asked %s, left %s"):format(tostring(asked), tostring(left)))
    end
  end
  vim.g.python3_host_prog = nil
end

-- A workspace is one project to neotest, asked from any of its packages.
do
  local web = require("noethervim.lib.web_dev.test")
  local at = tmp .. "/suites"
  local VITEST, JEST = '{"devDependencies":{"vitest":"5"}}', '{"devDependencies":{"jest":"30"}}'
  write(at .. "/npm/package.json", '{"workspaces":["apps/*"],"devDependencies":{"vitest":"5"}}')
  write(at .. "/npm/apps/a/package.json", "{}")
  write(at .. "/npm/node_modules/.bin/vitest")
  write(at .. "/pnpm/pnpm-workspace.yaml", "packages:\n  - 'libs/*'\n")
  write(at .. "/pnpm/package.json", "{}")
  write(at .. "/pnpm/libs/a/package.json", VITEST)
  write(at .. "/pnpm/libs/b/package.json", JEST)
  write(at .. "/pnpm/libs/a/src/x.ts")
  write(at .. "/none/package.json", '{"workspaces":["libs/*"]}')
  write(at .. "/none/libs/a/package.json", "{}")
  write(at .. "/one/package.json", VITEST)
  write(at .. "/one/src/x.ts")
  for _, case in ipairs({
    { "vitest", "npm", "npm" }, { "vitest", "npm/apps/a", "npm" }, { "jest", "npm/apps/a", nil },
    { "vitest", "pnpm", "pnpm" }, { "jest", "pnpm", "pnpm" }, { "vitest", "pnpm/libs/a/src", "pnpm" },
    { "vitest", "pnpm/libs/b", nil }, { "vitest", "none", nil }, { "vitest", "one/src", "one" }, { "jest", "one", nil },
  }) do
    ran = ran + 1
    local got = web.root(case[1], at .. "/" .. case[2])
    if got ~= (case[3] and at .. "/" .. case[3]) then fail("suite " .. case[1] .. " " .. case[2], tostring(got)) end
  end
end

-- Without Go, every key says the same of it.
do
  ran = ran + 1
  local go, path = assert(language.get("go")), vim.env.PATH
  write(tmp .. "/nogo/a.go", GOMAIN)
  vim.cmd.edit(tmp .. "/nogo/a.go")
  vim.bo.filetype = "go"
  vim.env.PATH = tmp .. "/none"
  local said ---@type string?
  plans.resolve("file", 0, function(plan) said = plan.error end)
  vim.wait(2000, function() return said ~= nil end, 5)
  local test = go.ready("test", { path = tmp .. "/nogo/a.go", dir = tmp .. "/nogo" })
  local card = go.toolchain()
  local bundle = language.bundle
  language.bundle = function() return "languages.go", true end
  local debug = language.ready("debug", 0)
  language.bundle = bundle
  vim.env.PATH = path
  ran = ran + 1
  if debug ~= test then fail("debugging without Go", tostring(debug)) end
  if said ~= test or said ~= card.text .. ": " .. card.link then fail("no Go", vim.inspect({ said, test, card.text })) end
end

-- gopls is not started without Go: looking for the root asks Go itself.
do
  ran = ran + 1
  local path = vim.env.PATH
  local with = dofile(root .. "/after/lsp/gopls.lua").root_dir
  vim.env.PATH = tmp .. "/none"
  local without = dofile(root .. "/after/lsp/gopls.lua").root_dir
  vim.env.PATH = path
  if with ~= nil or type(without) ~= "function" then fail("gopls without Go", vim.inspect({ with, without })) end
end

-- What a message says of a tool is true now, not when the session began.
do
  local web, project = require("noethervim.languages.javascript.node"), require("noethervim.project")
  local ctx = { ft = "typescript", path = tmp .. "/now/a.ts", dir = tmp }
  for _, case in ipairs({ { "20.11.1", false }, { "23.5.0", false }, { "24.1.0", true }, { "22.17.0", false }, { "22.18.0", true } }) do
    ran = ran + 1
    stub("node", "echo v" .. case[1])
    local exe, err = web.runner(ctx)
    if (exe ~= nil) ~= case[2] or (err and not err:find(case[1], 1, true)) then fail("node " .. case[1], tostring(exe or err)) end
  end
  ran = ran + 1
  write(tmp .. "/now/a.ts")
  local now, later = vim.uv.now, 0
  vim.uv.now = function() return now() + later end
  stub("mise", 'test -n "$MISE_OFFLINE" && echo /one/node')
  local first = project.tool("node", tmp .. "/now")
  stub("mise", "echo /two/node")
  later = 6000
  local second = project.tool("node", tmp .. "/now")
  -- The card names the Node that runs the file, and not the one on PATH.
  write(tmp .. "/now/node", "#!/bin/sh\necho v22.5.1")
  vim.uv.fs_chmod(tmp .. "/now/node", 493)
  stub("mise", "echo " .. tmp .. "/now/node")
  later = 12000
  ran = ran + 1
  local said = language.get("typescript").toolchain(tmp .. "/now/a.ts").text
  if said ~= "Node 22.5.1" then fail("the card's Node", said) end
  vim.uv.now = now
  os.remove(tmp .. "/bin/mise")
  if first ~= "/one/node" or second ~= "/two/node" then fail("version switched", first .. ", " .. second) end
end

-- A class the debugger opens again while jdtls is still answering is asked
-- for once, and the second caller has its text.
do
  ran = ran + 1
  local asked, second = 0, nil
  local buf = vim.api.nvim_create_buf(false, true)
  package.loaded.jdtls = { settings = { jdt_uri_timeout_ms = 2000 }, open_classfile = function(b)
    asked = asked + 1
    local answered = false
    vim.defer_fn(function()
      vim.api.nvim_buf_set_lines(b, 0, -1, false, { "class A {}" })
      vim.bo[b].modifiable, answered = false, true
    end, 60)
    vim.wait(2000, function() return answered end, 5)
  end }
  require("noethervim.lib.java.server").read_once()
  local open = require("jdtls").open_classfile
  vim.defer_fn(function()
    open(buf, "jdt://a")
    second = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  end, 10)
  open(buf, "jdt://a")
  vim.wait(500, function() return second ~= nil end, 5)
  package.loaded.jdtls = nil
  if asked ~= 1 or second ~= "class A {}" then fail("a class read twice", asked .. ", " .. tostring(second)) end
end

-- A step out of main() runs on; one into a library, or a stop that is not a
-- step, stays where it is.
do
  ran = ran + 1
  write(tmp .. "/leave/main.c")
  local dap = { listeners = { before = { event_stopped = {}, stackTrace = {} } } }
  require("noethervim.lib.debug.leave").setup(dap)
  local went = {}
  local session = { config = {}, _step = function(_, how) went[#went + 1] = how end }
  local function stop(reason, ...)
    local frames = vim.tbl_map(function(path) return { source = { path = path } } end, { ... })
    session.stopped_thread_id = 1
    dap.listeners.before.event_stopped.noethervim_leave(session, { threadId = 1, reason = reason })
    dap.listeners.before.stackTrace.noethervim_leave(session, nil, { stackFrames = frames }, { threadId = 1 })
    return #went
  end
  local mine, runtime = tmp .. "/leave/main.c", "/usr/lib/start.c"
  local counts = { stop("breakpoint", mine, runtime), stop("step", "/usr/lib/printf.c", mine, runtime),
    stop("step", mine, runtime), stop("step", runtime), stop("step", runtime), stop("breakpoint", mine), stop("exception", runtime) }
  if not vim.deep_equal(counts, { 0, 0, 0, 1, 1, 1, 1 }) then fail("a step out of main()", vim.inspect(counts)) end
end

-- What a debug entry does with the answer of its `fill`.
do
  local dap, said, notify = { ABORT = {} }, {}, vim.notify
  vim.notify = function(text) said[#said + 1] = text end
  write(tmp .. "/entry/a.lua", "")
  vim.cmd.edit(tmp .. "/entry/a.lua")
  vim.bo.filetype = "lua"
  for _, case in ipairs({ { "why not", true, 1 }, { false, true, 0 }, { nil, false, 0 } }) do
    ran, said = ran + 1, {}
    local entry = require("noethervim.lib.shared.debug").entry(dap, { name = "x", type = "t", own = true }, function(config)
      config.cwd = "/"
      return case[1]
    end)
    local config = entry()
    if (config.program == dap.ABORT) ~= case[2] or #said ~= case[3] or config.own or config.cwd ~= "/" or config.request ~= "launch"
      or entry.cwd then fail("debug entry", vim.inspect({ case, config, said })) end
  end
  vim.notify = notify
  vim.cmd.bwipeout()
end

-- Work in progress: the latest that has something to say is shown.
do
  ran = ran + 1
  local busy, seen = require("noethervim.statusline.busy"), {}
  local function look() seen[#seen + 1] = (busy.current() or {}).label or "nothing" end
  look()
  local first = busy.start("one")
  look()
  local says = "two" ---@type string?
  local second = busy.start(function() return says end)
  look()
  says = nil
  look()
  first()
  first()
  look()
  second()
  seen[#seen + 1] = tostring(busy.any())
  if table.concat(seen, " ") ~= "nothing one two one nothing false" then fail("busy", table.concat(seen, " ")) end
end

-- The tests that run, counted once an adapter tells of them one by one.
do
  ran = ran + 1
  local seen, client = {}, { listeners = {} }
  local function node(id) return { data = function() return { type = id == "file" and "file" or "test", name = id, id = id } end, children = function() return {} end } end
  function client:get_position(id) return node(id) end
  local notify = vim.notify
  vim.notify = function() end
  require("noethervim.lib.test.results").consumer(client)
  local function look() seen[#seen + 1] = (require("noethervim.statusline.busy").current() or {}).label or "nothing" end
  client.listeners.run("py", "file", { "file", "a", "b" }) look()
  client.listeners.results("py", { a = { status = "passed" } }, true) look()
  client.listeners.run("js", "c", { "c" }) look()
  client.listeners.results("py", { a = { status = "passed" }, b = { status = "failed" } }, false) look()
  client.listeners.results("js", {}, false) look()
  client.listeners.results("js", {}, false) look()
  if table.concat(seen, " ") ~= "testing testing 1/2 testing 1/3 testing nothing nothing" then fail("tests that run", table.concat(seen, " ")) end
  vim.wait(50)
  vim.notify = notify
end

-- Which CMake project is set up when its file is opened: not a library's.
do
  local yours = require("noethervim.lib.c_cpp.compile_commands").yours
  write(tmp .. "/open/app/build/CMakeCache.txt", "")
  for path, want in pairs({ ["/open/app"] = true, ["/open/app/build/x/dep"] = false, ["/open/app/_deps/json"] = false,
    ["/open/.cargo/registry/zlib"] = false, ["/open/node_modules/re2"] = false }) do
    ran = ran + 1
    vim.fn.mkdir(tmp .. path, "p")
    if yours(tmp .. path) ~= want then fail("set up on opening", path) end
  end
end

-- Setting a project up is asked for, with the command, until told otherwise.
do
  local ask, notice = require("noethervim.lib.c_cpp.compile_commands").ask, require("noethervim.util.notice")
  local select, config = vim.ui.select, plans.config
  local seen, answer, set, first = {}, nil, nil, nil
  vim.ui.select = function(items, opts, done)
    seen[#seen + 1] = "asked"
    first = opts.format_item(items[1])
    done(items[answer])
  end
  plans.config = function() return { configure = set } end
  local function try(a, b, root)
    answer, set = a, b
    root = root or "/p/a"
    ask(root, "CMake", ("cmake -S %s -B %s/build"):format(root, root), function() seen[#seen + 1] = "ran" end)
    seen[#seen + 1] = ";"
  end
  try(nil) try(1) try(1, true) try(1, false) try(3) try(1) try(2, nil, "/p/b") try(nil, nil, "/p/c") try(1, nil, "/p/a")
  vim.ui.select, plans.config = select, config
  ran = ran + 2
  if first ~= "Yes, run `cmake -S . -B build`" then fail("the command it asks about", tostring(first)) end
  -- Always wins for the projects that were not refused.
  local want = "asked ; asked ran ; ran ; ; asked ; ; asked ran ; ran ; ;"
  if table.concat(seen, " ") ~= want then fail("asking to set up", table.concat(seen, " ")) end
  notice.forget("configure-always")
end

-- CMake configures once for all who ask meanwhile.
do
  ran = ran + 1
  local top, answers, back = tmp .. "/once", 0, vim.notify
  write(top .. "/CMakeLists.txt", "project(x)")
  write(top .. "/a.c", "")
  stub("cmake", "echo x >> " .. top .. "/ran; sleep 0.1; exit 1")
  vim.notify = function() end
  for _ = 1, 3 do require("noethervim.languages.c.cmake").executables(top .. "/a.c", function(_, _, err) if err then answers = answers + 1 end end) end
  vim.wait(3000, function() return answers == 3 end, 5)
  vim.notify = back
  local runs = #vim.fn.readfile(top .. "/ran")
  if answers ~= 3 or runs ~= 1 or require("noethervim.statusline.busy").any() then fail("configured once", ("%d answers, %d runs"):format(answers, runs)) end
  stub("cmake")
end

-- Where clangd is told to look: a build directory it would not try itself.
for i, case in ipairs({
  { { ["CMakeLists.txt"] = "project(x)", ["CMakePresets.json"] = '{"configurePresets":[{"name":"dev","binaryDir":"${sourceDir}/build/dev"}]}',
    ["build/dev/CMakeCache.txt"] = "", ["build/dev/compile_commands.json"] = "[]" }, "build/dev" },
  { { ["CMakeLists.txt"] = "project(x)", ["build/CMakeCache.txt"] = "", ["build/compile_commands.json"] = "[]" }, nil },
  { { ["CMakeLists.txt"] = "project(x)", ["cmake-build-debug/CMakeCache.txt"] = "", ["cmake-build-debug/compile_commands.json"] = "[]",
    ["compile_commands.json"] = "[]" }, nil },
  { { ["meson.build"] = "project('x', 'c')", ["out/meson-info/intro-targets.json"] = "[]", ["out/compile_commands.json"] = "[]" }, "out" },
  { { ["CMakeLists.txt"] = "project(x)" }, nil },
}) do
  ran = ran + 1
  local top = tmp .. "/clangd/" .. i
  for path, text in pairs(case[1]) do write(top .. "/" .. path, text) end
  local dir = require("noethervim.lib.c_cpp.compile_commands").elsewhere(top)
  if dir ~= (case[2] and top .. "/" .. case[2]) then fail("clangd " .. i, tostring(dir)) end
end

-- The programs a debugger can join, by the port each one waits at.
do
  ran = ran + 1
  package.loaded["dap.utils"] = { get_processes = function() return { { name = "node --inspect-brk=9231 src/b.ts" },
    { name = "node --inspect=127.0.0.1:9240 c.js" }, { name = "node --inspect a.js" }, { name = "node --inspect=0.0.0.0:9241 gone.js" } } end }
  stub("curl", [[case "$4" in *:9229/*) t=a.js ;; *:9231/*) t=src/b.ts ;; *:9240/*) t=c.js ;; *) exit 7 ;; esac
echo "[{\"type\":\"node\",\"title\":\"$t\"}]"]])
  local found
  require("noethervim.lib.web_dev.debug").waiting(function(list) found = list end)
  vim.wait(3000, function() return found end, 5)
  if not vim.deep_equal(found, { { port = 9229, title = "a.js" }, { port = 9231, title = "src/b.ts" }, { port = 9240, title = "c.js" } }) then
    fail("programs a debugger can join", vim.inspect(found))
  end
  package.loaded["dap.utils"] = nil
  vim.uv.fs_unlink(tmp .. "/bin/curl")
end

-- The major version of Java, asked for without waiting.
for _, case in ipairs({ { 'openjdk version "27.0.1" 2026-10-21', 27 }, { 'java version "1.8.0_392"', 8 }, { "no such thing", nil } }) do
  ran = ran + 1
  stub("java", "echo '" .. case[1] .. "' >&2")
  vim.env.JAVA_HOME = nil
  local major, answered
  require("noethervim.lib.java").major(function(v) major, answered = v, true end)
  local early = answered
  vim.wait(3000, function() return answered end, 5)
  if early or not answered or major ~= case[2] then fail("java major: " .. case[1], tostring(major)) end
end

print(("%d checks, %d failing"):format(ran, failed))
vim.cmd(failed > 0 and "cquit 1" or "quitall!")
