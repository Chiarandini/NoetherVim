--- Swap a treesitter text object with its neighbour in the same list.
---
--- nvim-treesitter-textobjects' own swap takes the next capture anywhere
--- later in the buffer, so swapping a function's last parameter forward
--- swapped it with the first parameter of the next function, and a `.`
--- ran off the end of a list the same way. Here the neighbour must be a
--- sibling: a capture whose node has the same parent as the one under the
--- cursor (the parameter list, the itemize environment). At either end of
--- a list, or when nothing is under the cursor, it does nothing.
local M = {}

---@type { query: string, group: string, dir: integer, count: integer }?
local pending

local function shared()
  return require("nvim-treesitter-textobjects.shared")
end

--- The outermost node that spans exactly `range` (a Range6: start row,
--- col, byte, end row, col, byte). A capture is often a wrapper around a
--- single child of the same size, `required_parameter` around its name in
--- TypeScript; the wrapper is the list's child, so the climb goes to it.
---@return TSNode?
local function node_of(parser, range)
  local node = parser:named_node_for_range(
    { range[1], range[2], range[4], range[5] }, { ignore_injections = false })
  while node do
    local parent = node:parent()
    if not parent then break end
    local _, _, first, _, _, last = parent:range(true)
    if first ~= range[3] or last ~= range[6] then break end
    node = parent
  end
  return node
end

--- The nearest sibling capture after (dir > 0) or before `here`, chosen
--- as the plugin chooses its neighbour, among the captures whose node has
--- the same parent. Checking the parent, not just containment, keeps a
--- capture nested inside a sibling (the `{1, 2}` in `f(g{1, 2}, y)`) out.
---@return integer[]?
local function neighbour(bufnr, parser, here, query, group, dir)
  local node = node_of(parser, here)
  local holder = node and node:parent()
  if not holder then return end
  local _, _, h_first, _, _, h_last = holder:range(true)
  local function sibling(r)
    if r[3] < h_first or r[6] > h_last then return false end
    local n = node_of(parser, r)
    return n ~= nil and n ~= node and n:parent() == holder
  end
  local filter, score
  if dir > 0 then
    filter = function(r) return r[3] >= here[6] and sibling(r) end
    score = function(r) return -r[3] end
  else
    filter = function(r) return r[6] <= here[3] and sibling(r) end
    score = function(r) return r[6] end
  end
  local found = shared().find_best_range(bufnr, query, group, filter, score)
  -- The plugin returns an empty table, not nil, when there is no parser.
  return found and found[1] and found or nil
end

local function lsp_range(r)
  return { start = { line = r[1], character = r[2] }, ["end"] = { line = r[4], character = r[5] } }
end

--- The object under the cursor, or else the first one that starts later
--- on the cursor's line: `:4` (with 'nostartofline') and `0` leave the
--- cursor on the indentation in front of an `\item`, outside it. Never one
--- on a later line.
---@return integer[]?
local function object_here(bufnr, p)
  local here = shared().textobject_at_point(p.query, p.group, bufnr)
  if here then return here end
  local ahead = shared().textobject_at_point(p.query, p.group, bufnr, nil, { lookahead = true })
  if ahead and ahead[1] == vim.api.nvim_win_get_cursor(0)[1] - 1 then return ahead end
end

--- Swap once; returns false when there was nothing to swap with.
local function swap_once(bufnr, parser, p)
  local here = object_here(bufnr, p)
  if not here then return false end
  local other = neighbour(bufnr, parser, here, p.query, p.group, p.dir)
  if not other then return false end

  local function text(r)
    return table.concat(vim.api.nvim_buf_get_text(bufnr, r[1], r[2], r[4], r[5], {}), "\n")
  end
  -- The cursor follows the object to where it lands, which is where
  -- `other` starts: an extmark there moves with the edit before it.
  local ns = vim.api.nvim_create_namespace("noethervim_ts_swap")
  local mark = vim.api.nvim_buf_set_extmark(bufnr, ns, other[1], other[2], { right_gravity = false })
  vim.lsp.util.apply_text_edits({
    { range = lsp_range(here), newText = text(other) },
    { range = lsp_range(other), newText = text(here) },
  }, bufnr, "utf-8")
  local pos = vim.api.nvim_buf_get_extmark_by_id(bufnr, ns, mark, {})
  vim.api.nvim_buf_del_extmark(bufnr, ns, mark)
  if pos[1] then vim.api.nvim_win_set_cursor(0, { pos[1] + 1, pos[2] }) end
  return true
end

--- 'operatorfunc': `.` repeats the last swap, count included.
function M.operator()
  local p = pending
  if not p then return end
  local bufnr = vim.api.nvim_get_current_buf()
  if not vim.bo[bufnr].modifiable then
    vim.api.nvim_echo({ { "E21: Cannot make changes, 'modifiable' is off", "ErrorMsg" } }, true, {})
    return
  end
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or not parser then return end
  parser:parse(true)
  vim.cmd("normal! m'")
  for _ = 1, p.count do
    if not swap_once(bufnr, parser, p) then break end
    parser:parse(true)
  end
end

--- An `expr` mapping's right-hand side, as Neovim's own `]<Space>`: the
--- swap runs as the `g@l` it returns, in its place among the keys typed
--- or replayed by a macro, rather than after them.
local function start(query, group, dir)
  pending = { query = query, group = group or "textobjects", dir = dir, count = vim.v.count1 }
  vim.go.operatorfunc = "v:lua.require'noethervim.lib.treesitter.swap'.operator"
  return "g@l"
end

---@param query string
---@param group? string
---@return string
function M.next(query, group) return start(query, group, 1) end

---@param query string
---@param group? string
---@return string
function M.previous(query, group) return start(query, group, -1) end

return M
