--- "Edit this snippet": copy a plugin's snippet into a file of yours, in place
--- of the original.
---
--- The copy goes in wrapped in `replaces(...)` (noethervim.snippets), which
--- names the snippet it stands in for. While the copy loads, the original is
--- off, on every machine your config reaches, and deleting the copy brings
--- the original back. A snippet that is already yours just opens, as <CR>
--- would; one you already replaced opens your copy.
---
--- HOW THE SNIPPET IS FOUND
--- LuaSnip records the line its constructor was called from, which is the
--- line of the `(` after `s`. The Lua parser bundled with Neovim finds the
--- call there: the outermost call that is an entry of a table, so the
--- `t("x")` nested inside a snippet is never mistaken for it, and a helper
--- that builds the snippet (`env("align")`) is copied whole. A snippet made
--- in a loop is not an entry of any table; that one is left to copy by hand,
--- and its file opens instead.
---
--- WHAT ELSE COMES WITH IT
--- A snippet file declares its helpers at the top (`local tex_utils =
--- helper.tex_utils`, `local f = ls.function_node`). The copy brings the
--- top-level `local` lines it uses, and the ones those use in turn, and
--- skips any name your file already declares. Names are matched without
--- regard to scope, so a parameter that happens to share a helper's name
--- brings that helper along unneeded; that costs a line, never a broken copy.
---
--- WHERE IT GOES
--- Into the buffer of your file for that filetype, not onto disk: you see
--- it, `u` takes it back, and it takes effect when you save. With no file of
--- yours yet, LuaSnip/<ft>.lua is created; with several, you are asked.
--- It lands at the end of the table your file returns. An autosnippet goes
--- at the end of your second table where your file returns two
--- (`return { snippets }, { autosnippets }`); where it returns one, it goes
--- there and gains `snippetType = "autosnippet"`.

local M = {}

local files = require('noethervim.snippets.files')

--- A treesitter node (TSNode). Typed `any` because CI's type check runs
--- without Neovim's runtime library, where TSNode and its methods are unknown.
---@alias noethervim.Node any

--- @param src string
--- @return noethervim.Node root
local function parse(src)
  return vim.treesitter.get_string_parser(src, 'lua'):parse()[1]:root()
end

--- @param node noethervim.Node
--- @param src string
--- @return string
local function text(node, src)
  return vim.treesitter.get_node_text(node, src)
end

--- Names a node refers to: every identifier except table keys (`trig` in
--- `{ trig = "x" }`) and the right-hand side of `a.b` or `a:b`.
--- @param node noethervim.Node
--- @param src string
--- @param out? table<string, true>
--- @return table<string, true>
local function references(node, src, out)
  out = out or {}
  if node:type() == 'identifier' then
    local parent = node:parent()
    local skip = false
    if parent then
      local key = ({ dot_index_expression = 'field', method_index_expression = 'method',
        field = 'name' })[parent:type()]
      skip = key ~= nil and parent:field(key)[1] == node
    end
    if not skip then out[text(node, src)] = true end
  end
  for child in node:iter_children() do
    if child:named() then references(child, src, out) end
  end
  return out
end

--- @class noethervim.TopLocal
--- @field node noethervim.Node the whole statement
--- @field names string[]
--- @field value? noethervim.Node what its references are read from

--- The file's top-level `local` statements, in order.
--- @param root noethervim.Node
--- @param src string
--- @return noethervim.TopLocal[]
local function top_locals(root, src)
  local out = {}
  for child, field in root:iter_children() do
    if field == 'local_declaration' then
      local names, value = {}, nil
      if child:type() == 'function_declaration' then
        local name = child:field('name')[1]
        if name then names[1] = text(name, src) end
        value = child
      else
        local assignment = child:named_child(0)
        local list = assignment
        if assignment and assignment:type() == 'assignment_statement' then
          list = assignment:named_child(0)
          value = assignment:named_child(1)
        end
        if list and list:type() == 'variable_list' then
          for id in list:iter_children() do
            if id:type() == 'identifier' then names[#names + 1] = text(id, src) end
          end
        end
      end
      if #names > 0 then out[#out + 1] = { node = child, names = names, value = value } end
    end
  end
  return out
end

--- Every snippet call in the file: a call that is an entry of a table and
--- not inside another such call, so the `t("x")` nested in a snippet's
--- nodes never counts, and a helper that builds one (`env("align")`) does.
--- @param root noethervim.Node
--- @return noethervim.Node[]
local function snippet_calls(root)
  local out = {}
  local function walk(node, inside)
    for child in node:iter_children() do
      local is_call = child:type() == 'function_call' and node:type() == 'field'
      if is_call and not inside then out[#out + 1] = child end
      walk(child, inside or is_call)
    end
  end
  walk(root, false)
  return out
end

--- The value of a string literal node, or nil.
--- @param node noethervim.Node?
--- @param src string
--- @return string?
local function literal(node, src)
  if not (node and node:type() == 'string') then return nil end
  local fn = loadstring('return ' .. text(node, src))
  if not fn then return nil end
  setfenv(fn, {})
  local ok, value = pcall(fn)
  return ok and type(value) == 'string' and value or nil
end

--- What a call states outright about the snippet it builds, as literals:
--- its trigger, the first argument when that is a string or the `trig` of
--- a context table, and its `name`. A helper that builds the snippet
--- (`env("align")`) states its string arguments as possible triggers.
--- @param call noethervim.Node
--- @param src string
--- @return { triggers: string[], name: string? }
local function stated(call, src)
  local out = { triggers = {} }
  local args = call:field('arguments')[1]
  if not args then return out end
  local first = args:named_child(0)
  if first and first:type() == 'table_constructor' then
    for field in first:iter_children() do
      local key = field:type() == 'field' and field:field('name')[1]
      key = key and text(key, src)
      if key == 'trig' then out.triggers[#out.triggers + 1] = literal(field:field('value')[1], src) end
      if key == 'name' then out.name = literal(field:field('value')[1], src) end
    end
  elseif first and first:type() == 'string' then
    out.triggers[1] = literal(first, src)
  end
  if #out.triggers == 0 and not out.name then
    for arg in args:iter_children() do out.triggers[#out.triggers + 1] = literal(arg, src) end
  end
  return out
end

--- Whether `call` states that it builds `snip`: by its trigger, or by its
--- name where the trigger is built by code (`':thm%s?' .. regTrigger`) and
--- the name is written out ('Create Theorem'). A snippet without a name of
--- its own is named after its trigger, so only a name differing from the
--- trigger says anything.
--- @param call noethervim.Node
--- @param src string
--- @param snip table
--- @return boolean
local function states(call, src, snip)
  local said = stated(call, src)
  if vim.tbl_contains(said.triggers, snip.trigger) then return true end
  return said.name ~= nil and snip.name ~= snip.trigger and said.name == snip.name
end

--- The call in the file that builds `snip`. LuaSnip records the line, not
--- which call on it, and the file on disk may have changed since it was
--- loaded, so the call has to state the snippet (`states`) rather than just
--- sit on that line: a copy of the wrong one would switch the right one off.
--- Where several state it (`iff` twice), its place among them decides, as
--- noethervim.snippets.id.nth counts it. Where none does, the only call on
--- the recorded line is taken, and with more than one there, none is.
--- @param root noethervim.Node
--- @param src string
--- @param snip table
--- @param ft string
--- @param row integer the recorded line, 0-based
--- @return noethervim.Node?
local function find_call(root, src, snip, ft, row)
  local calls = snippet_calls(root)
  local stating = vim.tbl_filter(function(call) return states(call, src, snip) end, calls)
  if #stating == 1 then return stating[1] end
  if #stating > 1 then
    local nth, total = require('noethervim.snippets.id').nth(snip, ft)
    return total == #stating and stating[nth] or nil
  end
  local covering = vim.tbl_filter(function(call)
    local sr, _, er = call:range()
    return sr <= row and row <= er
  end, calls)
  return #covering == 1 and covering[1] or nil
end

--- The snippet call under the cursor: the one whose text the cursor is in,
--- else the first on its line.
--- @param root noethervim.Node
--- @param row integer 0-based
--- @param col integer 0-based
--- @return noethervim.Node?
local function call_at(root, row, col)
  local first
  for _, call in ipairs(snippet_calls(root)) do
    local sr, sc, er, ec = call:range()
    if sr <= row and row <= er then
      first = first or call
      if (row > sr or col >= sc) and (row < er or col < ec) then return call end
    end
  end
  return first
end

--- The top-level locals `call` needs, in file order: those it names, and
--- those they name, declared before the thing that names them.
--- @param locals noethervim.TopLocal[]
--- @param call noethervim.Node
--- @param src string
--- @return noethervim.TopLocal[]
local function dependencies(locals, call, src)
  local needed = {}
  --- The last declaration of `name` that starts before `row`.
  local function declaration(name, row)
    local best
    for idx, decl in ipairs(locals) do
      if decl.node:start() < row and vim.tbl_contains(decl.names, name) then best = idx end
    end
    return best
  end
  local queue = { { refs = references(call, src), row = call:start() } }
  while #queue > 0 do
    local item = table.remove(queue)
    for name in pairs(item.refs) do
      local idx = declaration(name, item.row)
      if idx and not needed[idx] then
        needed[idx] = true
        local decl = locals[idx]
        if decl.value then
          table.insert(queue, { refs = references(decl.value, src), row = decl.node:start() })
        end
      end
    end
  end
  local out = {}
  for idx, decl in ipairs(locals) do
    if needed[idx] then out[#out + 1] = decl end
  end
  return out
end

--- Rows of `node` (relative to its first) that continue a multi-line
--- string. Those are text, not code, and keep their indentation.
--- @param node noethervim.Node
--- @return table<integer, true>
local function string_rows(node)
  local base = node:start()
  local out = {}
  local function walk(n)
    if n:type() == 'string' then
      local sr, _, er = n:range()
      for r = sr + 1, er do out[r - base] = true end
      return
    end
    for child in n:iter_children() do walk(child) end
  end
  walk(node)
  return out
end

--- The call's text as lines, with `snippetType = "autosnippet"` added to
--- its context when `auto` and the callee is the snippet constructor.
--- @return string[] lines
--- @return boolean? marked false when an autosnippet could not be marked
local function call_lines(call, src, auto)
  local lines = vim.split(text(call, src), '\n', { plain = true })
  if not auto then return lines end
  local callee = call:field('name')[1]
  local name = callee and text(callee, src)
  local args = call:field('arguments')[1]
  local ctx = args and args:named_child(0)
  if not (ctx and vim.tbl_contains({ 's', 'snippet', 'ls.s', 'ls.snippet' }, name)) then
    return lines, false
  end
  local r0, c0 = call:start()
  local r, c, _, ec = ctx:range()
  local i = r - r0 + 1
  local col = (r == r0) and (c - c0) or c
  local line = lines[i]
  if ctx:type() == 'table_constructor' then
    if text(ctx, src):find('snippetType', 1, true) then return lines end
    local gap = line:sub(col + 2, col + 2):match('%s') and '' or ' '
    lines[i] = line:sub(1, col + 1) .. ' snippetType = "autosnippet",' .. gap .. line:sub(col + 2)
  elseif ctx:type() == 'string' and select(3, ctx:range()) == r then
    local ecol = (r == r0) and (ec - c0) or ec
    lines[i] = line:sub(1, col) .. ('{ trig = %s, snippetType = "autosnippet" }')
      :format(line:sub(col + 1, ecol)) .. line:sub(ecol + 1)
  else
    return lines, false
  end
  return lines
end

--- The indentation one level of `lines` uses: a tab, or the spaces the
--- first indented line starts with. `fallback` when nothing is indented.
--- @param lines string[]
--- @param fallback string
--- @return string
local function indent_unit(lines, fallback)
  for _, line in ipairs(lines) do
    local ws = line:match('^(%s+)%S')
    if ws then return ws:sub(1, 1) == '\t' and '\t' or ws end
  end
  return fallback
end

--- Leading whitespace `ws`, written in `from` levels, rewritten in `to`
--- levels, so a copy from a file indented with tabs reads right in one
--- indented with spaces, and the other way round.
--- @param ws string
--- @param from string
--- @param to string
--- @return string
local function convert(ws, from, to)
  if ws == '' or from == to then return ws end
  local tabs = select(2, ws:gsub('\t', ''))
  local spaces = #ws - tabs
  local width = from == '\t' and vim.o.tabstop or #from
  return string.rep(to, tabs + math.floor(spaces / width)) .. string.rep(' ', spaces % width)
end

--- Where the copy goes in `buf`: the `n`th table the file returns (the
--- second, where there is one, holds autosnippets), directly or through a
--- top-level local, and the statement it belongs to.
--- @param n integer
--- @return noethervim.Node? table
--- @return noethervim.Node? statement
local function target_table(root, src, n)
  for child in root:iter_children() do
    if child:type() == 'return_statement' then
      local list = child:named_child(0)
      local first = list and list:named_child(n - 1)
      if first and first:type() == 'table_constructor' then return first, child end
      if first and first:type() == 'identifier' then
        local name = text(first, src)
        for _, decl in ipairs(top_locals(root, src)) do
          if vim.tbl_contains(decl.names, name) and decl.value
            and decl.value:named_child(0)
            and decl.value:named_child(0):type() == 'table_constructor' then
            return decl.value:named_child(0), decl.node
          end
        end
      end
      return nil
    end
  end
end

--- @class noethervim.SnippetCopy
--- @field call noethervim.Node
--- @field src string the plugin file's text
--- @field deps noethervim.TopLocal[]
--- @field auto boolean
--- @field original { owner: string, file: string, trigger: string, nth?: integer }

--- Put `copy` into the buffer of `path`.
--- @param path string
--- @param copy noethervim.SnippetCopy
local function insert(path, copy)
  files.open(path)
  local buf = vim.api.nvim_get_current_buf()
  local src = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  local root = parse(src)
  -- An autosnippet goes with your others where your file keeps them apart
  -- (`return { ... }, { autosnippets }`); otherwise into the one table,
  -- marked as one.
  local tbl, stmt = nil, nil
  if copy.auto then tbl, stmt = target_table(root, src, 2) end
  local into_autos = tbl ~= nil
  if not tbl then tbl, stmt = target_table(root, src, 1) end

  local lines, marked = call_lines(copy.call, copy.src, copy.auto and not into_autos)
  if not tbl then
    vim.fn.setreg('"', table.concat(lines, '\n'), 'l')
    return vim.notify(('NoetherVim: %s does not end in `return { ... }`, so the snippet '
      .. 'was not placed. It is in the unnamed register: paste it with p.')
      :format(vim.fn.fnamemodify(path, ':t')), vim.log.levels.WARN)
  end

  -- Indentation: that of the last entry, else one level in from the brace.
  local unit = indent_unit(vim.api.nvim_buf_get_lines(buf, 0, -1, false),
    vim.bo[buf].expandtab and string.rep(' ', vim.fn.shiftwidth()) or '\t')
  local src_unit = indent_unit(vim.split(copy.src, '\n', { plain = true }), unit)
  local fields = {}
  for child in tbl:iter_children() do
    if child:type() == 'field' then fields[#fields + 1] = child end
  end
  local all = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local last = fields[#fields]
  local indent
  if last then
    indent = all[last:start() + 1]:match('^%s*')
  else
    indent = all[select(3, tbl:range()) + 1]:match('^%s*') .. unit
  end

  -- The copy, rebased: its first line carries no indentation of its own,
  -- the rest lose the plugin's and take ours. String contents stay put.
  local base = vim.split(copy.src, '\n', { plain = true })[copy.call:start() + 1]:match('^%s*')
  local keep = string_rows(copy.call)
  local o = copy.original
  local block = {
    indent .. 'replaces(',
    indent .. unit .. ('{ owner = %q, file = %q, trigger = %q%s },'):format(o.owner, o.file, o.trigger,
      o.nth and (', nth = %d'):format(o.nth) or ''),
  }
  for i, line in ipairs(lines) do
    if i == 1 then
      block[#block + 1] = indent .. unit .. line
    elseif keep[i - 1] then
      block[#block + 1] = line
    else
      local rest = vim.startswith(line, base) and line:sub(#base + 1) or line:gsub('^%s*', '')
      local lead, body = rest:match('^(%s*)(.*)$')
      block[#block + 1] = body == '' and '' or (indent .. unit .. convert(lead, src_unit, unit) .. body)
    end
  end
  block[#block + 1] = indent .. '),'

  -- Insert after the last entry (adding its separator if it has none), or
  -- just inside an empty table's brace.
  local row, col
  if last then
    local er, ec = select(3, last:range())
    local after = all[er + 1]:sub(ec + 1)
    local sep = after:match('^%s*[,;]')
    row, col = er, ec + (sep and #sep or 0)
    if not sep then
      vim.api.nvim_buf_set_text(buf, row, col, row, col, { ',' })
      col = col + 1
    end
  else
    row, col = tbl:start()
    col = col + 1
  end
  vim.api.nvim_buf_set_text(buf, row, col, row, col, vim.list_extend({ '' }, block))
  local copy_row = row + 2 -- the `replaces(` line: row + 1, 0-based

  -- The helpers it needs, above the statement holding the table: only
  -- names your file does not already declare there.
  local have = {}
  for _, decl in ipairs(top_locals(root, src)) do
    if stmt and decl.node:start() < stmt:start() then
      for _, name in ipairs(decl.names) do have[name] = true end
    end
  end
  local deps, added = {}, {}
  if not have.replaces then
    deps[#deps + 1] = 'local replaces = require("noethervim.snippets").replaces'
    added[#added + 1] = 'replaces'
  end
  for _, decl in ipairs(copy.deps) do
    local fresh = vim.tbl_filter(function(n) return not have[n] end, decl.names)
    if #fresh == #decl.names then
      vim.list_extend(deps, vim.split(text(decl.node, copy.src), '\n', { plain = true }))
      vim.list_extend(added, decl.names)
    end
  end
  if #deps > 0 and stmt then
    deps[#deps + 1] = ''
    vim.api.nvim_buf_set_lines(buf, stmt:start(), stmt:start(), false, deps)
    copy_row = copy_row + #deps
  end

  pcall(vim.api.nvim_win_set_cursor, 0, { copy_row, 0 })
  vim.cmd('normal! zz')

  local notes = {
    ('Copied `%s` from %s. Save to use your copy; the original switches off '
      .. 'while it loads. `u` takes it back.'):format(o.trigger, o.owner),
  }
  if #added > 0 then
    notes[#notes + 1] = ('Added at the top of your file: %s.')
      :format(table.concat(vim.tbl_map(function(n) return '`' .. n .. '`' end, added), ', '))
  end
  if marked == false then
    notes[#notes + 1] = 'The original is an autosnippet; set snippetType = "autosnippet" on the copy '
      .. 'if yours should expand without Tab.'
  end
  vim.notify(table.concat(notes, '\n'))
end

--- Where a copy of `original` already sits in one of `paths`' buffers. Not
--- yet saved, so not loaded either, which is why `M.edit` did not find it as
--- a replacement; copying again would put in a second one.
--- @param original { owner: string, file: string, trigger: string, nth?: integer }
--- @param paths string[]
--- @return string? path
--- @return integer? line
local function pending(original, paths)
  local needle = ('owner = %q, file = %q, trigger = %q')
    :format(original.owner, original.file, original.trigger)
    .. (original.nth and (', nth = %d'):format(original.nth) or '')
  for _, path in ipairs(paths) do
    local buf = vim.fn.bufnr(path)
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
      for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        if line:find(needle, 1, true) then return path, i end
      end
    end
  end
end

--- Copy `snip`, whose source is a plugin's file, into a file of yours.
--- @param snip table
--- @param ft string
function M.copy(snip, ft)
  local ls = require('luasnip')
  local src_info = ls.snippet_source.get(snip)
  local idty = require('noethervim.snippets.id').identity(snip, ft)
  if not (src_info and src_info.file and src_info.line and idty) then
    return vim.notify('NoetherVim: LuaSnip did not record where this snippet is defined, '
      .. 'so it cannot be copied.', vim.log.levels.WARN)
  end

  local src = table.concat(vim.fn.readfile(src_info.file), '\n')
  local root = parse(src)
  local call = find_call(root, src, snip, ft, src_info.line - 1)
  if not call then
    files.open(src_info.file, src_info.line)
    return vim.notify(('NoetherVim: `%s` is not written out where LuaSnip loaded it from, so '
      .. 'it cannot be copied on its own. Either code builds it, or the file changed since '
      .. 'Neovim started (restart after :Lazy update). Its file is open; copy what you need '
      .. 'by hand.'):format(idty.trigger), vim.log.levels.WARN)
  end

  local auto = vim.tbl_contains(ls.get_snippets(ft, { type = 'autosnippets' }) or {}, snip)
  local copy = {
    call = call, src = src, auto = auto,
    deps = dependencies(top_locals(root, src), call, src),
    original = { owner = idty.owner, file = idty.file, trigger = idty.trigger },
  }
  -- A file may hold one trigger twice on purpose (`iff` for prose and for
  -- maths). Then the trigger alone names neither, and `nth` says which.
  local nth, total = require('noethervim.snippets.id').nth(snip, ft)
  if total > 1 then copy.original.nth = nth end

  local own = files.own(ft, true)
  local paths = vim.tbl_map(function(f) return f.path end, own)
  paths[#paths + 1] = files.new_path(ft)
  local at, line = pending(copy.original, paths)
  if at then
    files.open(at, line)
    return vim.notify('NoetherVim: this snippet is already copied here. Save the file to use it.')
  end

  if #own == 0 then
    local path = files.new_path(ft)
    if not path then
      return vim.notify('NoetherVim: the user layer is off, so there is no file of yours '
        .. 'to copy the snippet into.', vim.log.levels.WARN)
    end
    if vim.fn.filereadable(path) == 0 then files.create(path) end
    return insert(path, copy)
  end
  if #own == 1 then return insert(own[1].path, copy) end
  vim.ui.select(own, {
    prompt = ('Copy `%s` into which file?'):format(idty.trigger),
    format_item = function(f) return vim.fn.fnamemodify(f.path, ':~') end,
  }, function(choice)
    if choice then insert(choice.path, copy) end
  end)
end

--- "Edit this snippet": open it when it is yours, open your copy when you
--- already replaced it, and otherwise copy it into a file of yours.
--- @param snip table
--- @param ft string
function M.edit(snip, ft)
  local ls = require('luasnip')
  local src = ls.snippet_source.get(snip)
  if src and src.file and files.access(src.file) == 'yours' then
    return files.open(src.file, src.line)
  end
  local w = require('noethervim.snippets.store').wanted()[snip]
  if w and w.source == 'replaced' and w.record.by then
    local mine = ls.snippet_source.get(w.record.by)
    if mine and mine.file then
      files.open(mine.file, mine.line)
      return vim.notify('NoetherVim: you already replaced this snippet; this is your copy.')
    end
  end
  M.copy(snip, ft)
end

--- "Edit this snippet" for the snippet under the cursor in a snippet file.
function M.at_cursor()
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  local ok, ls = pcall(require, 'luasnip')
  if not ok then
    return vim.notify('NoetherVim: LuaSnip is not available.', vim.log.levels.WARN)
  end
  files.load_for(path)
  local ft = files.ft_for(path)

  local src = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  local cursor = vim.api.nvim_win_get_cursor(0)
  local call = call_at(parse(src), cursor[1] - 1, cursor[2])
  if not call then
    return vim.notify('NoetherVim: the cursor is not on a snippet.', vim.log.levels.WARN)
  end
  local first, _, last = call:range()
  local said = stated(call, src)
  local real = files.canonical(path)
  for _, kind in ipairs({ 'snippets', 'autosnippets' }) do
    for _, snip in ipairs(ls.get_snippets(ft, { type = kind }) or {}) do
      local at = not snip.invalidated and ls.snippet_source.get(snip)
      if at and at.file and at.line and files.canonical(at.file) == real
        and at.line - 1 >= first and at.line - 1 <= last
        and ((#said.triggers == 0 and not said.name) or states(call, src, snip)) then
        return M.edit(snip, ft)
      end
    end
  end
  vim.notify(('NoetherVim: no loaded %s snippet comes from this spot.'):format(ft),
    vim.log.levels.WARN)
end

return M
