--- Rust: Cargo's targets, by where the file is.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.rust: noethervim.Language
local M = { name = "Rust", fts = { "rust" } }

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

function M.file(ctx, done)
  local root = M.root(ctx.path)
  if not root then
    local bin = require("noethervim.run").scratch(ctx.path)
    return done({ cmd = ("rustc --edition 2024 %s -o %s && %s"):format(esc(ctx.path), esc(bin), esc(bin))
      .. (ctx.args ~= "" and " " .. ctx.args or "") })
  end
  local rel = vim.fs.relpath(root, ctx.path) or ""
  -- examples/x.rs or examples/x/main.rs, and the same for the others.
  for dir, flag in pairs({ ["src/bin"] = "run --bin", examples = "run --example", tests = "test --test", benches = "bench --bench" }) do
    local name = rel:match("^" .. vim.pesc(dir) .. "/([^/]+)%.rs$") or rel:match("^" .. vim.pesc(dir) .. "/([^/]+)/")
    if name then return done({ cmd = ("cargo %s %s"):format(flag, name) .. args(ctx), cwd = root }) end
  end
  local names, default = M.binaries(root)
  if rel == "src/main.rs" and not default and names[1] then
    return done({ cmd = "cargo run --bin " .. names[1] .. args(ctx), cwd = root })
  end
  M.project(ctx, done)
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Rust project here (looked for Cargo.toml)." }) end
  local names, default = M.binaries(root)
  -- A library has nothing to run; its tests are the nearest true reading.
  if #names == 0 then return done({ cmd = "cargo test" .. args(ctx), cwd = root }) end
  if default then return done({ cmd = "cargo run" .. args(ctx), cwd = root }) end
  done({ choose = { prompt = "Run which binary?", items = vim.tbl_map(function(name)
    return { label = name, plan = { cmd = "cargo run --bin " .. name .. args(ctx), cwd = root } }
  end, names) } })
end

return M
