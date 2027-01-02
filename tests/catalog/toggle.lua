-- tests/catalog/toggle.lua: does editing init.lua leave a file that loads?
--
--   nvim --clean --headless -l tests/catalog/toggle.lua

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
vim.opt.rtp:prepend(root)
local toggle = require("noethervim.catalog.toggle")

local P, T, D = "languages.python", "tools.test", "tools.debug"
local function import(key) return '{ import = "noethervim.bundles.' .. key .. '" }' end
local failed, ran = 0, 0

--- The bundles a config ends up importing, in order.
local function imports(text)
  local got = {}
  local env = { require = function() return { setup = function(opts) got = opts.spec end } end }
  setfenv(assert(loadstring(text)), env)()
  return vim.tbl_map(function(entry) return ((entry.import or "?"):gsub("noethervim%.bundles%.", "")) end, got)
end

local function case(name, text, keys, want)
  ran = ran + 1
  local new = toggle.with_bundles(text, keys)
  local got = new and imports(new)
  if not vim.deep_equal(got, want) then
    failed = failed + 1
    print(("FAIL %s: wanted %s, got %s\n%s"):format(name, vim.inspect(want), vim.inspect(got), new or "(no edit)"))
  end
end

local function setup(spec) return 'require("lazy").setup({\n' .. spec .. "\n})\n" end
local I = "\t\t"
case("commented", setup("\tspec = {\n" .. I .. "-- " .. import(P) .. ",  -- venv\n" .. I .. "-- " .. import(T) .. ",\n\t},"), { P, T }, { P, T })
case("one commented, one not there", setup("\tspec = {\n" .. I .. "-- " .. import(P) .. ",\n\t},"), { P, T, D }, { P, T, D })
case("no trailing comma", setup("\tspec = {\n" .. I .. import(P) .. "\n\t},"), { T, D }, { P, T, D })
case("no trailing comma, a comment after", setup("\tspec = {\n" .. I .. import(P) .. " -- a } here\n" .. I .. "-- and, here\n\t},"), { T }, { P, T })
case("one line", setup("\tspec = { " .. import(P) .. " },"), { T, D }, { P, T, D })
case("one line, empty", setup("\tspec = {},"), { P }, { P })
case("brace after the last entry", setup("\tspec = {\n" .. I .. import(P) .. " },"), { T }, { P, T })
case("braces in strings", setup("\tspec = {\n" .. I .. "{ import = 'x}' },\n" .. I .. "{ import = [[y}]] },\n\t},"), { T }, { "x}", "y}", T })
case("a comment about spec first", "-- spec = { goes here }\n" .. setup("\tspec = {\n\t},"), { P }, { P })
case("enabled already", setup("\tspec = {\n" .. I .. import(P) .. ",\n\t},"), { P }, { P })
case("no spec table", 'require("lazy").setup({ { import = "x" } })\n', { P }, nil)
-- The starter itself.
do
  ran = ran + 1
  local text = table.concat(vim.fn.readfile(root .. "/init.lua.example"), "\n")
  local new = toggle.with_bundles(text, { P, "tools.task-runner", T, D })
  local _, changed = (vim.text.diff(text, new or "") --[[@as string]]):gsub("\n%+", "")
  if not new or not loadstring(new) or changed < 4 then
    failed = failed + 1
    print("FAIL init.lua.example: " .. tostring(changed) .. " lines")
  end
end
-- A copy of a bundle in your files counts as the bundle.
do
  ran = ran + 1
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/lua/plugins", "p")
  vim.fn.writefile({ "---@bundle go", "---@desc mine", "return {}" }, dir .. "/lua/plugins/golang.lua")
  vim.fn.writefile({ "return {}" }, dir .. "/lua/plugins/other.lua")
  vim.opt.rtp:prepend(dir)
  package.loaded["lazy.core.config"] = { spec = { modules = { "noethervim.bundles.tools.test", "plugins.golang", "plugins.other" } } }
  local got = require("noethervim.catalog.meta").enabled()
  if not vim.deep_equal(got, { ["tools.test"] = true, ["languages.go"] = true }) then
    failed = failed + 1
    print("FAIL a copied bundle: " .. vim.inspect(got))
  end
  -- And the health check names a module it uses that has moved.
  ran = ran + 1
  vim.fn.writefile({ 'require("noethervim.util")', 'require("noethervim.lib.moved")' }, dir .. "/lua/plugins/golang.lua", "a")
  local said, error_ = {}, vim.health.error
  vim.health.error = function(text) said[#said + 1] = text end ---@diagnostic disable-line: duplicate-set-field
  for _, name in ipairs({ "start", "ok", "warn", "info" }) do vim.health[name] = function() end end
  require("noethervim.health.bundles").check()
  vim.health.error = error_
  said = vim.tbl_filter(function(text) return text:find("no longer there") end, said)
  if #said ~= 1 or not said[1]:find("no longer there: noethervim.lib.moved$") then
    failed = failed + 1
    print("FAIL a copy that uses what is gone: " .. vim.inspect(said))
  end
end
print(("%d checks, %d failing"):format(ran, failed))
vim.cmd(failed > 0 and "cquit 1" or "quitall!")
