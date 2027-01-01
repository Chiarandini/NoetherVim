--- Rust: Cargo's targets, by where the file is.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.rust: noethervim.Language
local M = { name = "Rust", fts = { "rust" } }

M.debugger = "codelldb"

M.install = { text = "Rust comes from rustup", link = "https://rustup.rs" }

function M.root(path) return (project.up(path, { "Cargo.toml" })) end

local function args(ctx) return ctx.args ~= "" and " -- " .. ctx.args or "" end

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
  return nil, #found == 0 and "Cargo built no program here." or "Cargo built several programs: debug from the file of the one you want."
end

--- `target` is what Cargo is told to run: `--bin two`, or "" where it can
--- choose by itself.
local function cargo(ctx, root, target)
  target = target ~= "" and " " .. target or ""
  return { cmd = "cargo run" .. target .. args(ctx), cwd = root,
    build = "cargo build --message-format=json" .. target, program = built }
end

function M.file(ctx, done)
  local root = M.root(ctx.path)
  if not root then
    local bin = require("noethervim.run").scratch(ctx.path)
    local build = ("rustc --edition 2024 -g %s -o %s"):format(esc(ctx.path), esc(bin))
    return done({ cmd = build .. " && " .. esc(bin) .. (ctx.args ~= "" and " " .. ctx.args or ""),
      build = build, program = bin })
  end
  local rel = vim.fs.relpath(root, ctx.path) or ""
  local function named(dir)
    dir = vim.pesc(dir)
    return rel:match("^" .. dir .. "/([^/]+)%.rs$") or rel:match("^" .. dir .. "/([^/]+)/")
  end
  -- examples/x.rs or examples/x/main.rs, and the same for the others.
  if named("src/bin") then return done(cargo(ctx, root, "--bin " .. named("src/bin"))) end
  if named("examples") then return done(cargo(ctx, root, "--example " .. named("examples"))) end
  if named("tests") then return done({ cmd = "cargo test --test " .. named("tests") .. args(ctx), cwd = root }) end
  if named("benches") then return done({ cmd = "cargo bench --bench " .. named("benches") .. args(ctx), cwd = root }) end
  local names, default = M.binaries(root)
  if rel == "src/main.rs" and not default and names[1] then return done(cargo(ctx, root, "--bin " .. names[1])) end
  M.project(ctx, done)
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Rust project here (looked for Cargo.toml)." }) end
  local names, default = M.binaries(root)
  -- A library has nothing to run; its tests are the nearest true reading.
  if #names == 0 then return done({ cmd = "cargo test" .. args(ctx), cwd = root }) end
  if default then return done(cargo(ctx, root, "")) end
  done({ choose = { prompt = "Which binary?", items = vim.tbl_map(function(name)
    return { label = name, plan = cargo(ctx, root, "--bin " .. name) }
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

M.ANALYZER = "rust-analyzer, the Rust language server, is not installed, so this file gets no errors, completion or "
  .. "go-to-definition: rustup component add rust-analyzer"

function M.ready(kind, ctx)
  if vim.fn.executable("cargo") ~= 1 then return "Cargo is not installed. " .. M.install.text .. ": " .. M.install.link end
  if not M.root(ctx.path) and kind == "test" then
    return "Rust tests run through Cargo, and this file is in no project: `cargo init` makes its directory one."
  end
  if kind == "test" and vim.fn.executable("cargo-nextest") ~= 1 then
    return "Tests in the editor run through cargo-nextest, which is not installed: cargo install cargo-nextest --locked "
      .. "(or see https://nexte.st/docs/installation). `cargo test` in a terminal works without it."
  end
end

return M
