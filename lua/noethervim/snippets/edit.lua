--- :LuaSnipEdit (docs/design/snippets.md §15.5): the snippet files for this
--- buffer's filetypes, yours first, from snipdex's catalog. A plugin's file
--- opens read-only (snipdex decides who owns a file, §13); a filetype you
--- have no file for offers one, and writing it is asked first.

local M = {}

--- The filetypes whose snippets apply to this buffer, as LuaSnip computes
--- them: its own (split on '.'), what load_ft_func extends them with, and
--- `all`.
---@return string[]
local function filetypes()
  local fts = {}
  local ok_u, util = pcall(require, "luasnip.util.util")
  local ok_l, loader_util = pcall(require, "luasnip.loaders.util")
  if ok_u and ok_l then
    vim.list_extend(fts, util.get_snippet_filetypes())
    vim.list_extend(fts, loader_util.get_load_fts(vim.api.nvim_get_current_buf()))
  else
    vim.list_extend(fts, vim.split(vim.bo.filetype, ".", { plain = true, trimempty = true }))
    fts[#fts + 1] = "all"
  end
  local out, seen = {}, {}
  for _, ft in ipairs(fts) do
    -- An empty or odd filetype cannot name a file: it would propose ".lua".
    if ft:match("^[%w_%-]+$") and not seen[ft] then
      seen[ft] = true
      out[#out + 1] = ft
    end
  end
  return out
end

--- Where a new snippet file of yours for `ft` goes, or nil with no root.
---@param ft string
---@return string?
local function new_path(ft)
  local root = require("snipdex").user_root()
  return root and (root .. "/" .. ft .. ".lua") or nil
end

--- The skeleton of a new snippet file: it has to return a table, or
--- LuaSnip errors the next time it loads the filetype.
---@param path string
local function create(path)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  vim.fn.writefile({
    "-- " .. vim.fn.fnamemodify(path, ":t:r") .. " snippets",
    'local ls = require("luasnip")',
    "local s = ls.snippet",
    "local t = ls.text_node",
    "local i = ls.insert_node",
    'local fmta = require("luasnip.extras.fmt").fmta',
    "",
    "return {",
    "}",
  }, path)
end

--- Every snippet file for `ft`, yours first; with none of yours, a new one
--- is offered.
---@param ft string
---@return table[]
local function list(ft)
  local files = require("snipdex").files(ft)
  local yours = vim.tbl_filter(function(f) return f.tier == "user" end, files)
  if #yours == 0 then
    local path = new_path(ft)
    if path then
      local exists = vim.fn.filereadable(path) == 1
      table.insert(files, 1, { path = path, collection = "@user", tier = "user", access = "yours",
        new = not exists, loaded = false })
    end
  end
  return files
end

--- The left column: the tree a file of yours sits in, or its plugin.
local function owner(f)
  if f.tier == "user" then
    local root = f.path:match("^(.*)/LuaSnip/") or vim.fn.fnamemodify(f.path, ":h")
    return vim.fn.fnamemodify(root, ":~")
  end
  return f.collection
end

local function open_file(file, asked)
  if file.new and vim.fn.filereadable(file.path) == 0 then
    if not asked then
      -- Yes/No, not Create/Cancel: `&` marks the accelerator, and both of
      -- those start with C.
      local answer = vim.fn.confirm(
        ("You have no snippets of your own for this filetype.\nCreate %s?"):format(vim.fn.fnamemodify(file.path, ":~")),
        "&Yes\n&No", 2, "Question")
      if answer ~= 1 then return end
    end
    create(file.path)
  end
  require("noethervim.snippets.host").open(file.path)
end

local function pick_file(ft)
  local files = list(ft)
  if #files == 0 then
    return vim.notify(("LuaSnipEdit: no snippet files for %s"):format(ft), vim.log.levels.WARN)
  end
  if #files == 1 then return open_file(files[1], false) end
  local width = 0
  for _, f in ipairs(files) do width = math.max(width, vim.fn.strdisplaywidth(owner(f))) end
  vim.ui.select(files, {
    prompt = ("Snippet files for %s"):format(ft),
    format_item = function(f)
      local tag = f.new and "  (new)"
        or f.broken and "  (syntax error: none of it loads)"
        or (not f.loaded and f.tier == "user") and "  (not loaded)"
        or (f.access ~= "yours" and "  (read-only)" or "")
      local who = owner(f)
      return ("%s%s · %s%s"):format(who, string.rep(" ", width - vim.fn.strdisplaywidth(who)),
        f.file or vim.fn.fnamemodify(f.path, ":t"), tag)
    end,
  }, function(choice)
    if choice then open_file(choice, true) end
  end)
end

--- :LuaSnipEdit. Asks for a filetype when more than one applies, then for
--- a file when more than one serves it.
function M.edit()
  if vim.bo.filetype == "" then
    vim.notify('LuaSnipEdit: this buffer has no filetype, so only "all" snippets apply.\n'
      .. "Set one with :setfiletype <ft> if that is not what you meant.", vim.log.levels.WARN)
  end
  local fts = filetypes()
  if #fts == 1 then return pick_file(fts[1]) end
  vim.ui.select(fts, {
    prompt = "Snippets for which filetype?",
    format_item = function(ft)
      local yours = vim.tbl_filter(function(f) return f.tier == "user" end, require("snipdex").files(ft))
      local path = new_path(ft)
      if #yours > 0 or not path or vim.fn.filereadable(path) == 1 then return ft end
      return ft .. "   (creates a new file)"
    end,
  }, function(ft)
    if ft then pick_file(ft) end
  end)
end

return M
