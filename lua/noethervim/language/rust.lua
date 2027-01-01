--- Rust: Cargo's targets, by where the file is.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.rust: noethervim.Language
local M = { name = "Rust", fts = { "rust" } }

M.debugger = { package = "codelldb" }

M.errors = [[%Eerror: %m,%Eerror[%.%#]: %m,%C%*\s--> %f:%l:%c,thread%.%#panicked at %f:%l:%c:]]

M.error_says = "panicked at [^\n]+:\n([^\n]+)"

M.install = { text = "Rust comes from rustup", link = "https://rustup.rs" }

function M.root(path) return (project.up(path, { "Cargo.toml" })) end

function M.top(path)
  local root = M.root(path)
  return root and (project.workspace(root, "Cargo.toml", "[workspace]"))
end

---@param root string
---@return string?
local function package_name(root)
  return ("\n" .. (project.read(root .. "/Cargo.toml") or "")):match("\n%s*%[package%].-\n%s*name%s*=%s*[\"']([^\"']+)")
end

--- Where Cargo is started for the package at `root`, and how it is told which
--- package is meant: in a workspace, from its top, where you would type it
--- and where the paths you give the program begin.
---@param root string
---@return string cwd, string option  `` or ` -p name`
local function place(root)
  local top = project.workspace(root, "Cargo.toml", "[workspace]")
  local name = package_name(root)
  if top == root or not name then return root, "" end
  return top, " -p " .. name
end

--- The binaries of the package at `root`, by Cargo's own rules: src/main.rs
--- under the package's name, src/bin/*, and each [[bin]]. Read from files:
--- `cargo metadata` would cost a subprocess on every run.
---@param root string
---@return string[] names, boolean default whether plain `cargo run` can choose
function M.binaries(root)
  local toml = project.read(root .. "/Cargo.toml") or ""
  local package = (toml:match("%[package%](.*)") or ""):match('\n%s*name%s*=%s*"([^"]+)"')
  local names, seen = {}, {}
  local function add(name)
    if name and not seen[name] then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  if project.exists(root, "src/main.rs") then add(package) end
  for section in (toml .. "\n["):gmatch("%[%[bin%]%](.-)%f[%[]") do add(section:match('name%s*=%s*"([^"]+)"')) end
  for _, f in ipairs(vim.fn.glob(root .. "/src/bin/*.rs", true, true)) do add(vim.fn.fnamemodify(f, ":t:r")) end
  for _, f in ipairs(vim.fn.glob(root .. "/src/bin/*/main.rs", true, true)) do
    add(vim.fs.basename(vim.fs.dirname(f)))
  end
  return names, #names == 1 or toml:find("\ndefault%-run%s*=") ~= nil
end

---@param root string
---@return string?
local function default_run(root)
  return ("\n" .. (project.read(root .. "/Cargo.toml") or "")):match("\ndefault%-run%s*=%s*[\"']([^\"']+)")
end

--- The program in what `cargo build --message-format=json` prints, one JSON
--- object to a line.
---@param stdout string
---@return string? program, string? err
local function built(stdout)
  local found = {}
  for line in stdout:gmatch("[^\n]+") do
    local ok, msg = pcall(vim.json.decode, line, { luanil = { object = true } })
    if ok and type(msg) == "table" and msg.reason == "compiler-artifact" and msg.executable then
      found[#found + 1] = msg.executable
    end
  end
  if #found == 1 then return found[1] end
  return nil, #found == 0 and "Cargo built no program here." or "Cargo built several programs. Press `<F5>` in the file of the one you want."
end

--- The features Cargo.toml says a program needs: `required-features`. Cargo
--- does not turn them on, and refuses.
---@param root string
---@param kind "bin"|"example"
---@param name string
---@return string option  `` or ` --features a,b`
local function features(root, kind, name)
  local inside, called, needs = false, nil, nil
  local function found() return inside and called == name and needs end
  for line in ((project.read(root .. "/Cargo.toml") or "") .. "\n"):gmatch("(.-)\r?\n") do
    if line:find("^%s*%[") then
      if found() then break end
      inside, called, needs = line:find("^%s*%[%[" .. kind .. "%]%]") ~= nil, nil, nil
    elseif inside then
      called = line:match('^%s*name%s*=%s*"([^"]+)"') or called
      needs = line:match("^%s*required%-features%s*=%s*%[([^%]]*)%]") or needs
    end
  end
  local list = {}
  for feature in (found() or ""):gmatch('"([^"]+)"') do list[#list + 1] = feature end
  return #list > 0 and " --features " .. table.concat(list, ",") or ""
end

--- The plan for the program `name` of the package at `root`. Cargo is told
--- which one where it cannot choose by itself.
---@param ctx noethervim.RunContext
---@param root string
---@param name string
---@param tell boolean
---@param kind? "bin"|"example"
---@return noethervim.RunPlan
local function cargo(ctx, root, name, tell, kind)
  kind = kind or "bin"
  local cwd, package = place(root)
  local target = package .. (tell and (" --%s %s"):format(kind, name) or "") .. features(root, kind, name)
  local given = ctx.given(name)
  return { cmd = "cargo run" .. target .. (given ~= "" and " -- " .. given or ""), cwd = cwd, takes = name,
    build = "cargo build --message-format=json" .. target, program = built }
end

function M.file(ctx, done)
  local root = M.root(ctx.path)
  if not root then
    local bin = require("noethervim.run").scratch(ctx.path)
    local build = ("rustc --edition 2024 -g %s -o %s"):format(esc(ctx.path), esc(bin))
    return done({ cmd = build .. " && " .. esc(bin) .. (ctx.args ~= "" and " " .. ctx.args or ""),
      build = build, program = bin, takes = ctx.itself })
  end
  local rel = vim.fs.relpath(root, ctx.path) or ""
  local function named(dir)
    dir = vim.pesc(dir)
    return rel:match("^" .. dir .. "/([^/]+)%.rs$") or rel:match("^" .. dir .. "/([^/]+)/")
  end
  -- examples/x.rs or examples/x/main.rs, and the same for the others.
  if named("src/bin") then return done(cargo(ctx, root, named("src/bin"), true)) end
  if named("examples") then return done(cargo(ctx, root, named("examples"), true, "example")) end
  local cwd, package = place(root)
  if named("tests") then return done({ cmd = "cargo test" .. package .. " --test " .. named("tests"), cwd = cwd }) end
  if named("benches") then return done({ cmd = "cargo bench" .. package .. " --bench " .. named("benches"), cwd = cwd }) end
  local names, default = M.binaries(root)
  if rel == "src/main.rs" and not default and names[1] then return done(cargo(ctx, root, names[1], true)) end
  -- A library has nothing to run; its tests are the nearest true reading.
  if #names == 0 then return done({ cmd = "cargo test" .. package, cwd = cwd }) end
  M.project(ctx, done)
end

--- The programs of the workspace that `root` is a package of.
---@param ctx noethervim.RunContext
---@param root string
---@return { label: string, plan: noethervim.RunPlan }[]
local function programs(ctx, root)
  local top, text = project.workspace(root, "Cargo.toml", "[workspace]")
  local items = {}
  for _, dir in ipairs(text and project.members(top, text:match("%[workspace%].*"), "Cargo.toml") or {}) do
    local names, default = M.binaries(dir)
    for _, name in ipairs(names) do
      items[#items + 1] = { label = name, plan = cargo(ctx, dir, name, not (default and #names == 1)) }
    end
  end
  return items
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Rust project here (looked for Cargo.toml)." }) end
  local names, default = M.binaries(root)
  if #names == 0 then
    local items = programs(ctx, root)
    if #items == 1 then return done(items[1].plan) end
    if #items > 1 then return done({ choose = { prompt = "Which program?", items = items } }) end
    local cwd, package = place(root)
    return done({ cmd = "cargo test" .. package, cwd = cwd })
  end
  if default then return done(cargo(ctx, root, default_run(root) or names[1], false)) end
  done({ choose = { prompt = "Which binary?", items = vim.tbl_map(function(name)
    return { label = name, plan = cargo(ctx, root, name, true) }
  end, names) } })
end

--- Whether rust-analyzer runs, asked once. rustup puts a `rust-analyzer` on
--- PATH whether or not the component behind it is installed.
---@param done fun(fine: boolean)
function M.analyzer(done)
  if M._analyzer ~= nil then return done(M._analyzer) end
  if vim.fn.executable("rust-analyzer") ~= 1 then return done(false) end
  vim.system({ "rust-analyzer", "--version" }, { text = true }, vim.schedule_wrap(function(r)
    -- Not remembered when missing: it may be installed any moment.
    if r.code == 0 then M._analyzer = true end
    done(r.code == 0)
  end))
end

--- rust-analyzer as rustup has it, where it is installed and not on PATH:
--- adding the component again only answers that it is up to date.
---@return string? how
function M.off_path()
  if vim.fn.executable("rust-analyzer") == 1 then return nil end
  local there = require("noethervim.language").version({ "rustup", "which", "rust-analyzer" })
  if not there then return nil end
  local bin = vim.fs.normalize((vim.env.CARGO_HOME or "~/.cargo") .. "/bin")
  if not vim.uv.fs_stat(bin .. "/rust-analyzer") then bin = vim.fs.dirname(there) end
  return ("rust-analyzer is installed, but not on PATH. Add %s to PATH and restart Neovim."):format(vim.fn.fnamemodify(bin, ":~"))
end

M.ANALYZER = "rust-analyzer, the Rust language server, is not installed: `rustup component add rust-analyzer`"

function M.ready(kind, ctx)
  if vim.fn.executable("cargo") ~= 1 then return "Cargo is not installed, or not on your PATH. " .. M.install.text .. ": " .. M.install.link end
  if not M.root(ctx.path) and kind == "test" then
    return "Rust tests need a project: `cargo init`", "cargo init"
  end
  if kind == "test" and vim.fn.executable("cargo-nextest") ~= 1 then
    return "Running tests needs cargo-nextest: `cargo install cargo-nextest --locked`", "cargo install cargo-nextest --locked"
  end
end

function M.toolchain()
  local cargo = require("noethervim.language").version({ "cargo", "--version" })
  if not cargo then
    return { id = "toolchain", state = "missing", text = "Rust is not installed, or not on your PATH",
      absent = true, link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = cargo:match("^cargo [%d.]+") or cargo }
end

--- rust-analyzer, which is part of the toolchain and not of Mason.
function M.server()
  if require("noethervim.language").version({ "rust-analyzer", "--version" }) then return nil end
  local off_path = M.off_path()
  if off_path then return { id = "server", state = "missing", text = off_path } end
  return { id = "server", state = "missing", text = "rust-analyzer is not installed", cmd = "rustup component add rust-analyzer" }
end

function M.place(path)
  local root = M.root(path)
  if root then
    local name = package_name(root)
    local top = M.top(path) --[[@as string]]
    return { id = "project", state = "ok", cwd = root, text = name
      and "the package " .. project.described(name, top ~= root and (package_name(top) or vim.fs.basename(top)) or nil)
      or "the workspace " .. vim.fs.basename(root) }
  end
  return { id = "project", state = "note", outside = true, text = "no project: this file runs by itself, without libraries",
    cmd = "cargo init", cwd = vim.fs.dirname(path) }
end

--- Unit tests go in the file they test.
function M.test_file(ctx)
  if not M.root(ctx.path) or ctx.text():find("#%[test%]") or ctx.path:find("build%.rs$")
    or ctx.path:find("/examples/") or ctx.path:find("/tests/") or ctx.path:find("/benches/") then return nil end
  local fn = ("\n" .. ctx.text()):match("\n%s*pub fn ([%w_]+)") or "it"
  return { path = ctx.path, lines = { "", "#[cfg(test)]", "mod tests {", "    use super::*;", "", "    #[test]",
    ("    fn %s_works() {"):format(fn), "        assert_eq!(1 + 1, 2);", "    }", "}" } }
end

M.tests_inside = "^%s*#%[cfg%(test%)%]"

--- Tests in `tests/` are for the whole package.
function M.code_file(ctx)
  local root = M.root(ctx.path)
  if not root or not vim.startswith(ctx.path, root .. "/tests/") then return nil end
  return project.exists(root, "src", "lib.rs") or project.exists(root, "src", "main.rs") or false
end

function M.library() return { type = "cargo add " } end

function M.start()
  return { here = "cargo init", new = "cargo new hello && cd hello", open = "src/main.rs",
    link = "https://doc.rust-lang.org/cargo/getting-started/" }
end

M.commands = { { ":RustLsp explainError", "explain the error under the cursor" },
  { ":RustLsp expandMacro", "show what a macro expands to" }, { ":RustLsp runnables", "everything that can run" },
  { ":RustLsp openDocs", "the documentation of what is under the cursor" } }

M.learn = { { "The Rust book", "https://doc.rust-lang.org/book/" },
  { "Getting started with Cargo", "https://doc.rust-lang.org/cargo/getting-started/" } }

return M
