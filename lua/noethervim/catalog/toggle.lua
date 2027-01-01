-- enable/disable a bundle by editing the user's init.lua, with diff confirmation.

local M = {}

---@param category string
---@param name     string
---@return string  -- "noethervim.bundles.<category>.<name>"
function M.module_path(category, name)
  return ("noethervim.bundles.%s.%s"):format(category, name)
end

function M.init_lua_path()
  return vim.fn.stdpath("config") .. "/init.lua"
end

local function read_file(path)
  local fd = vim.uv.fs_open(path, "r", 438)
  if not fd then return nil, "cannot open " .. path end
  local stat = vim.uv.fs_fstat(fd)
  if not stat then vim.uv.fs_close(fd); return nil, "cannot stat " .. path end
  local data = vim.uv.fs_read(fd, stat.size, 0)
  vim.uv.fs_close(fd)
  return data
end

local function write_file(path, content)
  local fd = vim.uv.fs_open(path, "w", 420) -- 0644
  if not fd then return false, "cannot open " .. path .. " for writing" end
  vim.uv.fs_write(fd, content, 0)
  vim.uv.fs_close(fd)
  return true
end

---Find a *commented* `{ import = "<module_path>" }` line.
---@param lines string[]
---@param module_path string
---@return { idx: integer, line: string } | nil
function M.find_commented_import(lines, module_path)
  local needle = '{%s*import%s*=%s*"' .. vim.pesc(module_path) .. '"%s*}'
  for i, line in ipairs(lines) do
    if line:match("^%s*%-%-") and line:find(needle) then
      return { idx = i, line = line }
    end
  end
  return nil
end

---Find an *active* (uncommented) `{ import = "<module_path>" }` line.
---@param lines string[]
---@param module_path string
---@return { idx: integer, line: string } | nil
function M.find_active_import(lines, module_path)
  local needle = '{%s*import%s*=%s*"' .. vim.pesc(module_path) .. '"%s*}'
  for i, line in ipairs(lines) do
    if not line:match("^%s*%-%-") and line:find(needle) then
      return { idx = i, line = line }
    end
  end
  return nil
end

---The code of a Lua source with every comment and string blanked out, at the
---same length, so that a brace found in it is a brace of the code.
---@param text string
---@return string
local function code_only(text)
  local function blank(part) return (part:gsub("[^\n]", " ")) end
  local out, i = {}, 1
  while i <= #text do
    local rest_at = text:find("[%-\"'%[]", i)
    if not rest_at then out[#out + 1] = text:sub(i); break end
    out[#out + 1] = text:sub(i, rest_at - 1)
    local stop ---@type integer? the last character of the comment or string
    local long = text:match("^%-%-%[(=*)%[", rest_at) or text:match("^%[(=*)%[", rest_at)
    local quote = text:match("^[\"']", rest_at)
    if long then
      stop = select(2, text:find("]" .. long .. "]", rest_at, true)) or #text
    elseif text:sub(rest_at, rest_at + 1) == "--" then
      stop = (text:find("\n", rest_at, true) or #text + 1) - 1
    elseif quote then
      stop = rest_at + 1
      while stop <= #text and text:sub(stop, stop) ~= quote do
        stop = stop + (text:sub(stop, stop) == "\\" and 2 or 1)
      end
    end
    stop = stop and math.min(stop, #text) or rest_at
    local part = text:sub(rest_at, stop)
    out[#out + 1] = stop == rest_at and part or blank(part)
    i = stop + 1
  end
  return table.concat(out)
end

---Put `new_lines` at the end of the first `spec = { ... }` table of `text`.
---The entry before them gets the comma it may lack, and a table written on
---one line is opened up.
---@param text string
---@param new_lines string[]  without indentation
---@return string?
function M.insert_into_spec(text, new_lines)
  local code = code_only(text)
  local _, open = code:find("%f[%w_]spec%s*=%s*{")
  if not open then return nil end
  local depth, close = 1, open ---@type integer, integer?
  while depth > 0 do
    close = code:find("[{}]", close + 1)
    if not close then return nil end
    depth = depth + (code:sub(close --[[@as integer]], close) == "{" and 1 or -1)
  end

  local head, tail = text:sub(1, close - 1), text:sub(close)
  local last = code:sub(1, close - 1):find("[^%s][%s]*$") --[[@as integer]]
  if not code:sub(last, last):find("[,;{]") then head = head:sub(1, last) .. "," .. head:sub(last + 1) end

  local indent = M.detect_spec_indent(vim.split(text, "\n", { plain = true }))
  local block = indent .. table.concat(new_lines, "\n" .. indent) .. "\n"
  local own_line = head:match("\n([ \t]*)$")
  if own_line then return head:sub(1, #head - #own_line) .. block .. own_line .. tail end
  local base = text:sub(1, open):match("([ \t]*)[^\n]*$")
  return (head:gsub("%s+$", "")) .. "\n" .. block .. base .. tail
end

---Pick an indent string that matches existing entries inside the spec block.
---Prefers an existing `{ import = ... }` line (commented or active) so the
---inserted line aligns visually.
---@param lines string[]
---@return string
function M.detect_spec_indent(lines)
  for _, line in ipairs(lines) do
    local indent = line:match("^(%s*){%s*import%s*=")
    if indent then return indent end
  end
  for _, line in ipairs(lines) do
    local indent = line:match("^(%s*)%-%-%s*{%s*import%s*=")
    if indent then return indent end
  end
  return "\t\t"
end

---@param module_path string
---@param indent      string|nil
function M.build_import_line(module_path, indent)
  return ("%s{ import = \"%s\" },"):format(indent or "", module_path)
end

---Remove leading "-- " (or "--") from line `idx`, preserving indentation.
function M.uncomment_line(lines, idx)
  local out = {}
  for i, l in ipairs(lines) do out[i] = l end
  out[idx] = out[idx]:gsub("^(%s*)%-%-%s?", "%1", 1)
  return out
end

---Insert "-- " after the leading indent of line `idx`.
function M.comment_line(lines, idx)
  local out = {}
  for i, l in ipairs(lines) do out[i] = l end
  out[idx] = out[idx]:gsub("^(%s*)", "%1-- ", 1)
  return out
end

---Render a unified diff between two line lists. Adds a `--- path` / `+++ path`
---header.
---@param before string[]
---@param after  string[]
---@param path   string
---@return string
function M.unified_diff(before, after, path)
  local before_str = table.concat(before, "\n") .. "\n"
  local after_str  = table.concat(after,  "\n") .. "\n"
  local body = vim.text.diff(before_str, after_str, { result_type = "unified", ctxlen = 3 })
  local header = ("--- %s\n+++ %s\n"):format(path, path)
  return header .. (body or "")
end

---Split file content into lines, dropping the trailing empty element produced
---by a final `\n`. Returns the lines and a flag indicating whether the
---original ended with a newline so we can preserve it on write-back.
local function split_lines(content)
  local lines = vim.split(content, "\n", { plain = true })
  local trailing_nl = false
  if lines[#lines] == "" then
    table.remove(lines)
    trailing_nl = true
  end
  return lines, trailing_nl
end

local function join_lines(lines, trailing_nl)
  local out = table.concat(lines, "\n")
  if trailing_nl then out = out .. "\n" end
  return out
end

---The text of init.lua with every bundle of `keys` enabled: a commented
---import is uncommented, any other goes to the end of the spec table.
---@param content string
---@param keys string[]  `languages.python`
---@return string? new  nil when the file has a shape this cannot edit safely
function M.with_bundles(content, keys)
  local lines = vim.split(content, "\n", { plain = true })
  local rest = {}
  for _, key in ipairs(keys) do
    local module_path = "noethervim.bundles." .. key
    if not M.find_active_import(lines, module_path) then
      local hit = M.find_commented_import(lines, module_path)
      if hit then
        lines = M.uncomment_line(lines, hit.idx)
      else
        rest[#rest + 1] = M.build_import_line(module_path)
      end
    end
  end
  local new = table.concat(lines, "\n") ---@type string?
  if #rest > 0 then new = M.insert_into_spec(new --[[@as string]], rest) end
  -- Never offer a file that Neovim could not start from, where it could
  -- before.
  if not new or (loadstring(content) and not loadstring(new)) then return nil end
  return new
end

---Whether init.lua has the bundle on, which this session may not know yet.
---@param key string  `languages.python`
---@return boolean
function M.in_init(key)
  local content = read_file(M.init_lua_path())
  return content ~= nil and M.find_active_import(split_lines(content), "noethervim.bundles." .. key) ~= nil
end

---Enable several bundles in one change: show its diff, and write it when
---accepted. Where the file cannot be edited, the lines to add are copied.
---@param keys string[]  `languages.python`
---@param after? fun()  once it is accepted or not
function M.enable_all(keys, after)
  local path = M.init_lua_path()
  local content, err = read_file(path)
  if not content then
    return vim.notify("NoetherVim: " .. err, vim.log.levels.ERROR)
  end
  local lines = split_lines(content)
  local on = require("noethervim.catalog.meta").enabled()
  -- init.lua first: a bundle switched off there a moment ago still runs in
  -- this session, and its line is only commented.
  keys = vim.tbl_filter(function(key)
    local module_path = "noethervim.bundles." .. key
    return not M.find_active_import(lines, module_path)
      and not (on[key] and not M.find_commented_import(lines, module_path))
  end, keys)
  if #keys == 0 then
    return vim.notify("NoetherVim: enabled already. A bundle enabled a moment ago loads when Neovim starts again.",
      vim.log.levels.INFO)
  end
  local names = table.concat(vim.tbl_map(function(key) return key:match("[^.]+$") end, keys), ", ")

  local new = M.with_bundles(content, keys)
  if not new then
    local snippet = table.concat(vim.tbl_map(function(key)
      return M.build_import_line("noethervim.bundles." .. key)
    end, keys), "\n")
    vim.fn.setreg("+", snippet)
    vim.fn.setreg('"', snippet)
    return vim.notify(("NoetherVim: could not modify init.lua automatically.\n"
      .. "Add this to your spec block (copied to + and \" registers):\n%s"):format(snippet), vim.log.levels.WARN)
  end

  require("noethervim.inspect.diff_modal").confirm({
    title   = (#keys == 1 and "Enable bundle: %s" or "Enable bundles: %s"):format(names),
    diff    = M.unified_diff(lines, (split_lines(new)), path),
    on_done = function(accepted)
      if after then vim.schedule(after) end
      if not accepted then
        return vim.notify("NoetherVim: nothing was changed", vim.log.levels.INFO)
      end
      local ok, werr = write_file(path, new)
      if not ok then return vim.notify("NoetherVim: " .. werr, vim.log.levels.ERROR) end
      vim.notify(("NoetherVim: enabled %s.\nQuit Neovim and start it again to load %s. The first start installs "
        .. "what %s, which takes a minute."):format(names, #keys == 1 and "it" or "them",
        #keys == 1 and "it needs" or "they need"), vim.log.levels.INFO)
    end,
  })
end

---@param category string
---@param name     string
function M.enable(category, name) M.enable_all({ category .. "." .. name }) end

---Disable a bundle by re-commenting its active import line.
---@param category string
---@param name     string
function M.disable(category, name)
  local module_path = M.module_path(category, name)
  local path = M.init_lua_path()
  local content, err = read_file(path)
  if not content then
    return vim.notify("NoetherVim: " .. err, vim.log.levels.ERROR)
  end
  local lines, trailing_nl = split_lines(content)

  local hit = M.find_active_import(lines, module_path)
  if not hit then
    -- Imported from one of your plugin files instead: that is where it goes.
    local dir = vim.fn.stdpath("config") .. "/lua/plugins"
    for _, file in ipairs(vim.fn.glob(dir .. "/**/*.lua", false, true)) do
      local text = read_file(file) or ""
      if text:find('import%s*=%s*"' .. vim.pesc(module_path) .. '"') then
        return vim.notify(("NoetherVim: bundle %q is imported from %s, not init.lua; remove the import there")
          :format(name, vim.fn.fnamemodify(file, ":~")), vim.log.levels.WARN)
      end
    end
    vim.notify(
      ("NoetherVim: bundle %q is not enabled via init.lua " ..
       "(loaded via another mechanism, or already disabled?)"):format(name),
      vim.log.levels.WARN
    )
    return
  end

  local new_lines = M.comment_line(lines, hit.idx)
  local diff = M.unified_diff(lines, new_lines, path)
  require("noethervim.inspect.diff_modal").confirm({
    title   = ("Disable bundle: %s"):format(name),
    diff    = diff,
    on_done = function(accepted)
      if not accepted then
        vim.notify("NoetherVim: bundle disable cancelled", vim.log.levels.INFO)
        return
      end
      local ok, werr = write_file(path, join_lines(new_lines, trailing_nl))
      if not ok then return vim.notify("NoetherVim: " .. werr, vim.log.levels.ERROR) end
      vim.notify(
        ("NoetherVim: bundle %q disabled.\n" ..
         "Restart Neovim for the change to take effect."):format(name),
        vim.log.levels.INFO
      )
    end,
  })
end

return M
