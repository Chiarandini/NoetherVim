--- Snippet files: whose each one is, how it opens, and what its buffer
--- offers. Also :LuaSnipEdit, which lists them.
---
--- ONE RULE FOR HOW A SNIPPET FILE OPENS
--- However a snippet file is reached (SearchLeader+es, <CR> in the snippet
--- picker, :e, gf), who owns it decides how it opens:
---
---   yours                 editable.
---   a plugin's checkout   outside lazy.nvim's install root (`dev = true`, or
---                         a `dir`): 'readonly', which :w! still writes,
---                         because that is the plugin you maintain.
---   a plugin's installed  not modifiable. lazy.nvim manages that copy, and
---   copy                  an edit there is lost on the next :Lazy update.
---
--- The first installed copy you open says so, once, and names the two
--- things you can do instead (noethervim.util.notice).
---
--- WHY OWNERSHIP COMES FROM LAZY'S REGISTRY
--- A path-prefix test gets it wrong both ways: the dev config symlinks
--- LuaSnip/ in from another tree, so your own files resolve outside
--- stdpath("config"), while a dev checkout is nowhere near stdpath("data").
--- noethervim.snippets.id does the attribution; this module adds whether a
--- plugin's file is lazy's installed copy or a checkout of your own.
---
--- THE KEYS IN A SNIPPET FILE
---   <LocalLeader>cs   the snippet picker, showing only this file, with the
---                     cursor on the snippet you were reading.
---   <LocalLeader>ce   a plugin's file only: copy the snippet under the
---                     cursor into a file of yours, in place of this one
---                     (noethervim.snippets.copy).

local M = {}

local id = require('noethervim.snippets.id')

--- fs_realpath, not resolve(): it collapses symlinks *and* normalises case.
---@param path string
---@return string
local function canonical(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end
M.canonical = canonical

--- lazy.nvim's install root, canonical, or nil without lazy.
---@return string?
local function lazy_root()
  local ok, config = pcall(require, 'lazy.core.config')
  local root = ok and config.options and config.options.root
  return root and canonical(root) or nil
end

---@alias noethervim.SnippetFileAccess 'yours'|'checkout'|'installed'

--- Who owns a snippet file, and so how it opens.
---@param path string
---@return noethervim.SnippetFileAccess access
---@return string owner a lazy plugin name, or 'config' / 'absolute' for yours
function M.access(path)
  local owner = id.owner(path)
  if owner == 'config' or owner == 'absolute' then
    return 'yours', owner
  end
  local root = lazy_root()
  if root and vim.startswith(canonical(path), root .. '/') then
    return 'installed', owner
  end
  return 'checkout', owner
end

--- Every snippet file LuaSnip knows about, by canonical path, with the
--- filetype it serves. Empty until LuaSnip has loaded.
---@return table<string, string>
local function registered()
  local out = {}
  if not package.loaded.luasnip then return out end
  local ok, data = pcall(require, 'luasnip.loaders.data')
  if not ok then return out end
  for _, key in ipairs({ 'lua_ft_paths', 'snipmate_ft_paths', 'vscode_ft_paths' }) do
    for ft, paths in pairs(data[key] or {}) do
      for path in pairs(paths) do
        out[canonical(path)] = ft
      end
    end
  end
  return out
end

--- The filetype a snippet file serves, when LuaSnip has registered it.
---@param path string
---@return string?
function M.ft_of(path)
  return registered()[canonical(path)]
end

--- The filetype a snippet file serves: LuaSnip's registry, else where it
--- sits, LuaSnip/<ft>.lua or <ft>/<name>.lua.
---@param path string
---@return string
function M.ft_for(path)
  local ft = M.ft_of(path)
  if ft then return ft end
  local parent = vim.fn.fnamemodify(path, ':h:t')
  return parent == 'LuaSnip' and vim.fn.fnamemodify(path, ':t:r') or parent
end

--- Load the snippets of the snippet file `path`: the plugin that ships it,
--- if lazy.nvim has not loaded it yet (NoetherVim-tex loads on the first tex
--- buffer, and registers its snippets only then), and then its filetype.
---@param path string
function M.load_for(path)
  local _, owner = M.access(path)
  local ok, config = pcall(require, 'lazy.core.config')
  local plugin = ok and config.plugins[owner]
  if plugin and not (plugin._ and plugin._.loaded) then
    pcall(require('lazy.core.loader').load, owner, { cmd = 'NoetherVim snippets' })
  end
  M.load_ft(M.ft_for(path))
end

--- Load `ft`'s snippets now, as LuaSnip does for the first buffer of that
--- filetype, and mark it loaded so a file registered for it later loads at
--- once too. Registered is not loaded: LuaSnip lists every file of a lazy
--- collection when it starts, and reads them per filetype on first use, so
--- a snippet file read before then has nothing loaded to list or copy.
---@param ft string
function M.load_ft(ft)
  local ok, session = pcall(require, 'luasnip.session')
  if not ok or session.loaded_fts[ft] then return end
  for _, loader in ipairs({ 'from_lua', 'from_snipmate', 'from_vscode' }) do
    local ok_l, mod = pcall(require, 'luasnip.loaders.' .. loader)
    if ok_l and mod._load_lazy_loaded_ft then pcall(mod._load_lazy_loaded_ft, ft) end
  end
  session.loaded_fts[ft] = true
end

--- Whether `path` is a snippet file. LuaSnip's registry when it has loaded
--- the file; otherwise the layout yours and most plugins' use,
--- LuaSnip/<ft>.lua or LuaSnip/<ft>/<name>.lua, so a file opened before the
--- first InsertEnter still counts.
---
--- The layout test excludes the LuaSnip plugin's own tree, which is also a
--- directory named LuaSnip: its sources are not snippets, and treating them
--- as such would lock them and explain them as "snippets from LuaSnip".
---@param path string
---@return boolean
function M.is_snippet_file(path)
  if path == '' then return false end
  if registered()[canonical(path)] then return true end
  local shallow = path:match('/LuaSnip/[^/]+%.lua$') or path:match('/LuaSnip/[^/]+/[^/]+%.lua$')
  return shallow ~= nil and id.owner(path) ~= 'LuaSnip'
end

--- `<LocalLeader>` as you would press it.
---@return string
local function localleader()
  return vim.fn.keytrans(vim.g.maplocalleader or '\\')
end

--- The once-ever explanation for an installed plugin's snippet file.
---@param owner string
local function explain(owner)
  local notice = require('noethervim.util.notice')
  if notice.seen('snippets.read-only') then return end
  notice.mark('snippets.read-only')
  local ll = localleader()
  local lines = notice.wrap(('These snippets come with %s, which lazy.nvim manages. '
    .. 'This copy is read-only: a change here would be lost at the next '
    .. ':Lazy update.'):format(owner), 58)
  vim.list_extend(lines, {
    '',
    ('  Change a snippet      %sce on it: copies it into your own'):format(ll),
    '                        file and switches this one off',
    ('  Disable a snippet     %scs, then <C-x> on it'):format(ll),
    '',
  })
  -- As wide as the widest line: a long <LocalLeader> (`<Space>`) widens
  -- the key lines past the paragraph's 58.
  local width = 58
  for _, line in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(line)) end
  local left, right = '<Esc>  close', 'This shows once.'
  lines[#lines + 1] = left .. string.rep(' ', math.max(2, width - #left - #right)) .. right
  notice.float({ lines = lines, width = width })
end

--- Apply the rule above to a snippet file's buffer and give it the keys.
---
--- The options are set every time, since `:e` reads the file again and
--- resets 'readonly' from its permissions. The keys and the explanation
--- come once a buffer.
---@param buf integer
function M.attach(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  local access, owner = M.access(path)
  local lua = path:match('%.lua$') ~= nil
  if access == 'installed' then
    vim.bo[buf].readonly = true
    -- Unless it already holds changes, which only a file recognised late
    -- can (opened before LuaSnip knew it): then 'readonly' alone, so `u`
    -- can still take them back.
    if not vim.bo[buf].modified then vim.bo[buf].modifiable = false end
  elseif access == 'checkout' then
    vim.bo[buf].readonly = true
  end
  if vim.b[buf].noethervim_snippet_file then return end
  vim.b[buf].noethervim_snippet_file = access

  -- Only over the file it is about, in front of you and in Normal mode: a
  -- file recognised late, or loaded without being shown (a session
  -- restore), waits until you enter it. The notice is about Lua snippet
  -- files, and names <LocalLeader>ce, which only they have.
  if access == 'installed' and lua then
    local function ready()
      if vim.api.nvim_get_current_buf() ~= buf or vim.fn.mode() ~= 'n' then return false end
      explain(owner)
      return true
    end
    vim.schedule(function()
      if ready() or not vim.api.nvim_buf_is_valid(buf) then return end
      vim.api.nvim_create_autocmd('BufEnter', {
        buffer = buf, once = true,
        callback = function() vim.schedule(ready) end,
      })
    end)
  end

  local ll = '<LocalLeader>'
  vim.keymap.set('n', ll .. 'cs', function()
    require('noethervim.inspect').snippets({
      file = path,
      line = vim.api.nvim_win_get_cursor(0)[1],
    })
  end, { buf = buf, desc = 'snippet picker for this file' })
  if access ~= 'yours' and lua then
    vim.keymap.set('n', ll .. 'ce', function()
      require('noethervim.snippets.copy').at_cursor()
    end, { buf = buf, desc = 'copy this snippet into your own file' })
  end
end

--- Open a snippet file under the rule above, at `line` when given.
---@param path string
---@param line? integer
function M.open(path, line)
  -- Not `:edit` on the buffer already in front: with unsaved changes, as
  -- your snippet file has right after a copy, that raises E37.
  if canonical(vim.api.nvim_buf_get_name(0)) ~= canonical(path) then
    vim.cmd.edit(vim.fn.fnameescape(path))
  end
  M.attach(vim.api.nvim_get_current_buf())
  if line and line > 0 then
    pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
    vim.cmd('normal! zzzv')
  end
end

--- Apply the rule to snippet files however they are opened. Registered at
--- startup rather than when LuaSnip loads: a file opened with :e before the
--- first InsertEnter is still a snippet file.
function M.setup()
  local group = vim.api.nvim_create_augroup('noethervim.snippet_files', { clear = true })
  vim.api.nvim_create_autocmd('BufReadPost', {
    group = group,
    pattern = { '*.lua', '*.snippets', '*.json' },
    desc = 'noethervim: snippet files open by who owns them',
    callback = function(ev)
      if M.is_snippet_file(ev.match) then M.attach(ev.buf) end
    end,
  })
  -- A file read before LuaSnip had registered it, and not under a LuaSnip/
  -- folder (NoetherVim-tex's snippets/acronyms/tex/, say), was not known for
  -- a snippet file when it opened. Catch it once LuaSnip knows.
  local scheduled = false
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'LuasnipSnippetsAdded',
    desc = 'noethervim: apply the snippet-file rule to files opened earlier',
    callback = function()
      if scheduled then return end
      scheduled = true
      vim.schedule(function()
        scheduled = false
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_loaded(buf) and not vim.b[buf].noethervim_snippet_file
            and vim.bo[buf].buftype == '' and M.is_snippet_file(vim.api.nvim_buf_get_name(buf)) then
            M.attach(buf)
          end
        end
      end)
    end,
  })
end

-- ── Your files ───────────────────────────────────────────────────────

--- Where a new snippet file of yours for `ft` goes, or nil with the user
--- layer off: there is no config to write into.
---@param ft string
---@return string?
function M.new_path(ft)
  local dir = require('noethervim.config').user_dir()
  return dir and (dir .. '/LuaSnip/' .. ft .. '.lua') or nil
end

--- Write the skeleton of a new snippet file. A file has to return a table;
--- an empty one would make LuaSnip error the next time it loads the
--- filetype.
---@param path string
function M.create(path)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ':h'), 'p')
  vim.fn.writefile({
    '-- ' .. vim.fn.fnamemodify(path, ':t:r') .. ' snippets',
    'local ls = require("luasnip")',
    'local s = ls.snippet',
    'local t = ls.text_node',
    'local i = ls.insert_node',
    'local fmta = require("luasnip.extras.fmt").fmta',
    '',
    'return {',
    '}',
  }, path)
end

---@class noethervim.SnippetFile
---@field path string
---@field access noethervim.SnippetFileAccess
---@field owner string the label's left column: a plugin name, or the tree above LuaSnip/
---@field new? boolean not written yet
---@field unloaded? boolean on disk, but LuaSnip has not loaded it
---@field broken? boolean yours, and Lua cannot compile it, so LuaSnip loads none of it

--- Every snippet file for `ft`: yours first, then each plugin's, by name.
---@param ft string
---@return noethervim.SnippetFile[]
function M.list(ft)
  local out, seen = {}, {}
  local ok, data = pcall(require, 'luasnip.loaders.data')
  if ok then
    for _, key in ipairs({ 'lua_ft_paths', 'snipmate_ft_paths', 'vscode_ft_paths' }) do
      for path in pairs((data[key] or {})[ft] or {}) do
        local real = canonical(path)
        if not seen[real] then
          seen[real] = true
          local access, owner = M.access(path)
          if access == 'yours' then
            -- The tree it came from, which is whatever sits above LuaSnip/,
            -- so an extra_snippet_paths entry reads honestly too.
            local root = path:match('^(.*)/LuaSnip/') or vim.fn.fnamemodify(path, ':h')
            owner = vim.fn.fnamemodify(root, ':~')
          end
          local broken = access == 'yours' and path:match('%.lua$') and select(2, loadfile(path)) ~= nil
          out[#out + 1] = { path = path, access = access, owner = owner, broken = broken or nil }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    local am, bm = a.access == 'yours', b.access == 'yours'
    if am ~= bm then return am end
    if a.owner ~= b.owner then return a.owner:lower() < b.owner:lower() end
    return vim.fn.fnamemodify(a.path, ':t') < vim.fn.fnamemodify(b.path, ':t')
  end)
  return out
end

--- Your own files for `ft`. `lua_only` leaves out VS Code and snipmate
--- files, which a copied Lua snippet cannot go into.
---@param ft string
---@param lua_only? boolean
---@return noethervim.SnippetFile[]
function M.own(ft, lua_only)
  return vim.tbl_filter(function(f)
    return f.access == 'yours' and (not lua_only or f.path:match('%.lua$') ~= nil)
  end, M.list(ft))
end

-- ── :LuaSnipEdit ────────────────────────────────────────────────────

--- The filetypes whose snippets apply to this buffer, as LuaSnip computes
--- them: the buffer's own (split on '.'), what load_ft_func extends them
--- with, and `all`.
---@return string[]
local function filetypes()
  local fts = {}
  local ok_u, util = pcall(require, 'luasnip.util.util')
  local ok_l, loader_util = pcall(require, 'luasnip.loaders.util')
  if ok_u and ok_l then
    vim.list_extend(fts, util.get_snippet_filetypes())
    vim.list_extend(fts, loader_util.get_load_fts(vim.api.nvim_get_current_buf()))
  else
    vim.list_extend(fts, vim.split(vim.bo.filetype, '.', { plain = true, trimempty = true }))
    fts[#fts + 1] = 'all'
  end
  local out, seen = {}, {}
  for _, ft in ipairs(fts) do
    -- An empty or odd filetype cannot name a file: it would propose ".lua".
    if ft:match('^[%w_%-]+$') and not seen[ft] then
      seen[ft] = true
      out[#out + 1] = ft
    end
  end
  return out
end

--- Open `file`, writing it first when it is new. `asked` is false when the
--- reader was never shown a list, so creating the file is put to them here:
--- writing into your config is never a side effect of browsing.
---@param file noethervim.SnippetFile
---@param asked boolean
local function open_file(file, asked)
  -- On disk already, but LuaSnip did not load it (a syntax error, usually):
  -- open it rather than writing a skeleton over it.
  if file.new and vim.fn.filereadable(file.path) == 0 then
    if not asked then
      -- Yes/No, not Create/Cancel: `&` marks the accelerator, and both of
      -- those start with C, so one letter would answer for both.
      local answer = vim.fn.confirm(
        ('You have no snippets of your own for this filetype.\nCreate %s?')
          :format(vim.fn.fnamemodify(file.path, ':~')),
        '&Yes\n&No', 2, 'Question')
      if answer ~= 1 then return end
    end
    M.create(file.path)
  end
  M.open(file.path)
end

--- The files for one filetype, yours first. A filetype you have no file
--- for offers one, marked `(new)`.
---@param ft string
local function pick_file(ft)
  local files = M.list(ft)
  if #M.own(ft) == 0 then
    local path = M.new_path(ft)
    if path then
      local root = vim.fn.fnamemodify(vim.fn.fnamemodify(path, ':h:h'), ':~')
      local exists = vim.fn.filereadable(path) == 1
      table.insert(files, 1, { path = path, access = 'yours', owner = root,
        new = not exists, unloaded = exists })
    end
  end
  if #files == 0 then
    return vim.notify(('LuaSnipEdit: no snippet files for %s'):format(ft), vim.log.levels.WARN)
  end
  if #files == 1 then
    return open_file(files[1], false)
  end

  local width = 0
  for _, f in ipairs(files) do width = math.max(width, vim.fn.strdisplaywidth(f.owner)) end
  vim.ui.select(files, {
    prompt = ('Snippet files for %s'):format(ft),
    format_item = function(f)
      local tag = f.new and '  (new)' or f.unloaded and '  (not loaded)'
        or f.broken and '  (syntax error: none of it loads)'
        or (f.access ~= 'yours' and '  (read-only)' or '')
      return ('%s%s · %s%s'):format(f.owner, string.rep(' ', width - vim.fn.strdisplaywidth(f.owner)),
        vim.fn.fnamemodify(f.path, ':t'), tag)
    end,
  }, function(choice)
    if choice then open_file(choice, true) end
  end)
end

--- :LuaSnipEdit. Asks for a filetype when more than one applies, then for
--- a file when more than one serves it.
function M.edit()
  -- Without this the prompt quietly offers "all", which reads as a bug when
  -- you believe you are in a Rust buffer and the file is named tmp.rust:
  -- Neovim maps .rs, not .rust, so the buffer has no filetype at all.
  if vim.bo.filetype == '' then
    vim.notify(
      'LuaSnipEdit: this buffer has no filetype, so only "all" snippets apply.\n'
        .. 'Set one with :setfiletype <ft> if that is not what you meant.',
      vim.log.levels.WARN)
  end
  local fts = filetypes()
  if #fts == 1 then return pick_file(fts[1]) end
  vim.ui.select(fts, {
    prompt = 'Snippets for which filetype?',
    format_item = function(ft)
      local path = M.new_path(ft)
      if #M.own(ft) > 0 or not path or vim.fn.filereadable(path) == 1 then return ft end
      return ft .. '   (creates a new file)'
    end,
  }, function(ft)
    if ft then pick_file(ft) end
  end)
end

return M
