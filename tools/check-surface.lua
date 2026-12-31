-- tools/check-surface.lua: what a config calls in NoetherVim outside the
-- names `:help noethervim-api` declares. Pure text, no plugins loaded.
--
--   nvim -l tools/check-surface.lua [config dir]   (default ~/.config/nvim)
--   nvim --headless -l tools/check-surface.lua --docs
--
-- --docs checks NoetherVim's own advice instead: the Lua in the manual, the
-- README, the guides and the templates, which users copy into their files.
-- It also checks that every name the section lists exists.
--
-- The allowed names are read from that help section itself, so the table a
-- reader sees and the one checked here are one list. A name is allowed when
-- the table lists its module bare (`require("noethervim.run")`), or lists
-- the field used (`require("noethervim.theme").tweak(groups)`). Fields are
-- found where the require is indexed directly, and through a local the
-- module is assigned to (`local theme = require(...)`, then `theme.tweak`).
-- Any field starting with `_` is private whatever the table says.
--
-- Prints file:line: name for each use outside the table and exits non-zero
-- on any. CI runs --docs; run it on the maintainer's config before each tag.

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local docs = arg[1] == "--docs"
local dir = vim.fs.normalize(not docs and arg[1] or (vim.env.HOME .. "/.config/nvim"))

--- module -> { whole = true } or { fields = { [name] = true } }
local allowed = {}
do
  local doc = vim.fn.readfile(root .. "/doc/noethervim.txt")
  local inside = false
  for _, line in ipairs(doc) do
    if line:find("*noethervim-api*", 1, true) then
      inside = true
    elseif inside and line:find("^=====") or (inside and line:find("^%-%-%-%-%-")) then
      break
    elseif inside then
      for mod, rest in line:gmatch('require%("(noethervim[%w_.]*)"%)([%.:]?[%w_]*)') do
        allowed[mod] = allowed[mod] or { fields = {} }
        local field = rest:match("^[%.:]([%w_]+)")
        if field then allowed[mod].fields[field] = true else allowed[mod].whole = true end
      end
    end
  end
  assert(next(allowed), "no require() lines found under *noethervim-api* in doc/noethervim.txt")
end

local function ok(mod, field)
  if field and field:sub(1, 1) == "_" then return false end
  local a = allowed[mod]
  if not a then return false end
  return a.whole or field == nil or a.fields[field] == true
end

local MOD = "[\"'](noethervim[%w_.]*)[\"']"
local hits, seen = {}, {}

--- The lines of the fenced Lua blocks of a help or markdown file, every other
--- line blank, so that line numbers stay those of the file.
---@param lines string[]
---@param help boolean
local function code_lines(lines, help)
  local out, inside = {}, false
  for i, line in ipairs(lines) do
    out[i] = ""
    if inside then
      if (help and line:find("^%S")) or (not help and line:find("^%s*```")) then
        inside = false
      else
        out[i] = line
      end
    end
    if not inside and line:find(help and ">lua$" or "^%s*```lua") then inside = true end
  end
  return out
end

---@param path string
---@param lines? string[]
local function check_file(path, lines)
  lines = lines or vim.fn.readfile(path)
  local aliases = {} ---@type table<string, string> local name -> module
  local function report(lnum, mod, field)
    local hit = ("%s:%d: %s%s"):format(vim.fn.fnamemodify(path, ":~"), lnum, mod, field and ("." .. field) or "")
    if not ok(mod, field) and not seen[hit] then
      seen[hit] = true
      table.insert(hits, hit)
    end
  end
  for lnum, line in ipairs(lines) do
    local code = line:gsub("%-%-.*$", "")
    -- `noethervim-tex` and the like are other plugins: the module must be
    -- `noethervim` itself or a `noethervim.` path.
    for mod, after in code:gmatch("require%s*%(?%s*" .. MOD .. "%s*%)?()") do
      local field = code:sub(after):match("^[%.:]([%w_]+)")
      local alias = code:match("local%s+([%w_]+)%s*=%s*require%s*%(?%s*[\"']" .. vim.pesc(mod) .. "[\"']%s*%)?%s*$")
      if alias then aliases[alias] = mod elseif not field then report(lnum, mod, nil) end
      if field then report(lnum, mod, field) end
    end
    for alias, mod in code:gmatch("local%s+[%w_]+%s*,%s*([%w_]+)%s*=%s*pcall%(%s*require%s*,%s*" .. MOD .. "%s*%)") do
      aliases[alias] = mod
    end
    for alias, mod in pairs(aliases) do
      for field in code:gmatch("%f[%w_]" .. alias .. "[%.:]([%w_]+)") do
        report(lnum, mod, field)
      end
    end
  end
end

local count = 0
---@param where string
---@param suffix string
local function check_dir(where, suffix)
  local files = vim.fs.find(function(name) return vim.endswith(name, suffix) end,
    { path = where, type = "file", limit = math.huge })
  table.sort(files)
  for _, path in ipairs(files) do
    -- docs/design quotes names from before the names were settled.
    if not path:find("/docs/design/", 1, true) then
      count = count + 1
      check_file(path, suffix == ".md" and code_lines(vim.fn.readfile(path), false) or nil)
    end
  end
end

if docs then
  check_file(root .. "/doc/noethervim.txt", code_lines(vim.fn.readfile(root .. "/doc/noethervim.txt"), true))
  check_file(root .. "/README.md", code_lines(vim.fn.readfile(root .. "/README.md"), false))
  check_file(root .. "/init.lua.example")
  count = 3
  check_dir(root .. "/docs", ".md")
  check_dir(root .. "/templates", ".lua")

  vim.opt.rtp:prepend(root)
  for mod, a in vim.spairs(allowed) do
    local found, m = pcall(require, mod)
    if not found then
      table.insert(hits, ("doc/noethervim.txt: %s is listed, and does not load"):format(mod))
    else
      for field in vim.spairs(a.fields) do
        if m[field] == nil then
          table.insert(hits, ("doc/noethervim.txt: %s.%s is listed, and does not exist"):format(mod, field))
        end
      end
    end
  end
else
  check_dir(dir, ".lua")
end

for _, h in ipairs(hits) do print(h) end
if #hits > 0 then
  print(("check-surface: %d problem(s) against :help noethervim-api"):format(#hits))
  os.exit(1)
end
print(("check-surface: ok (%d files)"):format(count))
