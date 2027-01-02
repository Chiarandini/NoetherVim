--- The start of lua/plugins/<filetype>.lua for a language without a bundle:
--- its language server, highlighting and formatter.

local M = {}

--- The servers nvim-lspconfig has for `ft`. The ones for dozens of filetypes,
--- spelling and the like, are left out.
---@param ft string
---@return string[]
function M.servers(ft)
  local found, seen = {}, {}
  for _, path in ipairs(vim.api.nvim_get_runtime_file("lsp/*.lua", true)) do
    local name = vim.fs.basename(path):sub(1, -5)
    local list = not seen[name] and table.concat(vim.fn.readfile(path), "\n"):match("filetypes%s*=%s*(%b{})")
    local fts = {}
    for entry in (list or ""):gmatch("[\"']([^\"']+)[\"']") do fts[#fts + 1] = entry end
    if #fts <= 8 and vim.tbl_contains(fts, ft) then
      seen[name] = true
      found[#found + 1] = name
    end
  end
  table.sort(found)
  return found
end

--- Whether Mason can install the server. Not known before its first
--- connection.
---@param server string
---@return boolean
local function in_mason(server)
  local ok, mappings = pcall(function() return require("mason-lspconfig").get_mappings().lspconfig_to_package end)
  return ok and mappings[server] ~= nil
end

--- What the file begins with. A name that is not known is left for you, in a
--- line that is a comment until then.
---@param ft string
---@param name string  the language
---@return string[]
function M.lines(ft, name)
  local servers = M.servers(ft)
  local parser = vim.treesitter.language.get_lang(ft) or ft
  local ok, parsers = pcall(require, "nvim-treesitter.parsers")
  local known = ok and parsers[parser] ~= nil
  local server = #servers == 1 and servers[1] or "NAME"
  local install = (#servers ~= 1 or in_mason(server)) and (', ensure_installed = { "%s" }'):format(server) or ""
  local lines = {
    ("-- Editing %s. This is read when Neovim starts."):format(name),
    "return {",
    "  -- The language server. `:help lspconfig-all` describes them.",
    ('  %s{ "neovim/nvim-lspconfig", opts = { servers = { "%s" }%s } },'):format(#servers == 1 and "" or "-- ", server, install),
    "",
    "  -- The highlighting.",
    ('  %s{ "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "%s" } } },'):format(known and "" or "-- ",
      known and parser or "NAME"),
    "",
    "  -- The formatter. `:help conform-formatters` lists them.",
    ('  -- { "stevearc/conform.nvim", opts = { formatters_by_ft = { ["%s"] = { "NAME" } } } },'):format(ft),
    "}",
  }
  if #servers > 1 then
    table.insert(lines, 4, ("  -- For this filetype there are: %s."):format(table.concat(servers, ", ")))
  end
  return lines
end

--- What lua/languages/<filetype>.lua begins with. A name that is not known is
--- left for you.
---@param ft string
---@return string[]
function M.language_lines(ft)
  return {
    ("-- How to run, test and debug %s."):format(ft),
    "-- `:help noethervim-own-language` says where the fields are listed, and",
    "-- `:NoetherVim templates` has a complete file, for Zig.",
    "",
    "---@type noethervim.LanguageFile",
    "return {",
    ("  name = %q,"):format(ft),
    "  -- Its main program, and the page that says how to get it.",
    '  install = { exe = "NAME", link = "https://NAME" },',
    "",
    "  -- The file at the top of a project, and the command that makes one.",
    '  -- root = { "NAME" },',
    '  -- start = "NAME",',
    "",
    "  -- What runs a file, and what runs a project.",
    '  -- file = "NAME {file}",',
    '  -- project = "NAME",',
    "",
    "  -- What runs all the tests.",
    '  -- tests = "NAME",',
    "}",
  }
end

--- The buttons for a language nothing describes yet.
---@param ft string
---@return noethervim.CheckButton[]
function M.begin(ft)
  local read = { does = "Read how it works", help = "noethervim-own-language" }
  local dir = require("noethervim.config").user_dir()
  if not dir then return { read } end
  local short = ("lua/languages/%s.lua"):format(ft)
  local path = vim.fs.normalize(dir .. "/" .. short)
  local there = vim.uv.fs_stat(path) ~= nil
  return { { does = there and "Open" or "Set one up", what = there and short or "in " .. short, open = { path = path,
    lines = not there and function() return M.language_lines(ft) end or nil,
    say = "Fill in each `NAME`, and remove the `--` before what you use. Run `:w` to save it." } }, read }
end

--- The button for it. A file that is there is opened.
---@param ft string
---@param name string
---@return noethervim.CheckButton?
function M.button(ft, name)
  local dir = require("noethervim.config").user_dir()
  if not dir then return nil end
  local short = ("lua/plugins/%s.lua"):format(ft)
  local path = vim.fs.normalize(dir .. "/" .. short)
  local there = vim.uv.fs_stat(path) ~= nil
  return { does = there and "Open" or "Set one up", what = there and short or "in " .. short, open = { path = path,
    lines = not there and function() return M.lines(ft, name) end or nil,
    say = "Fill in each `NAME` and remove the `--` before it. Run `:w` to save it, then restart Neovim." } }
end

return M
