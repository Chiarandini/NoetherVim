-- The checks tests/sentinel/run.sh runs, inside the Neovim under test. They
-- read effective values, never NoetherVim's modules; the KEYS checks, which
-- are about what the keymap picker says, are the exception.

-- Known defects, by check. Delete a line with the fix.
local KNOWN = {} ---@type table<string, string>

-- What a start here may say: about this machine, not about NoetherVim.
local EXPECTED = {
  "tree-sitter CLI not found",
  "cannot query terminal size", -- image.nvim, headless
  "name your vault in obsidian.nvim's `workspaces`", -- there is none to name
}

local out = {}
local function check(id, ok, what, got)
  local known = KNOWN[id]
  local verdict = ok and (known and "XPASS" or "pass") or (known and "xfail" or "FAIL")
  if not ok then what = what .. (known and ("  [" .. known .. "]") or ("  got: " .. vim.inspect(got):gsub("%s+", " "))) end
  out[#out + 1] = ("%-12s %-6s %s"):format(id, verdict, what)
end

local function desc(lhs, mode) return vim.fn.maparg(lhs, mode, false, true).desc end
local function is(id, got, want, what) check(id, got == want, what, got) end

local said = {} ---@type string[] errors from loading plugins by hand

-- Headless Neovim has no UI, and UIEnter is what starts lazy.nvim's VeryLazy
-- and much of snacks.
local function ui_enter()
  vim.api.nvim_exec_autocmds("UIEnter", { modeline = false })
  vim.wait(5000, function() return vim.g.did_very_lazy end)
  vim.wait(500)
end

local function load_all()
  local names = {}
  for name, p in pairs(require("lazy.core.config").plugins) do
    if not p._.loaded then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local ok, err = pcall(function() require("lazy").load({ plugins = { name } }) end)
    if not ok then said[#said + 1] = name .. ": " .. tostring(err) end
  end
  vim.wait(500)
end

--- Warnings and errors since Neovim started: the notifier's history, which
--- NoetherVim replays early notifications into, and :messages.
local function unexpected()
  local list = vim.list_extend({}, said)
  for _, n in ipairs(require("snacks").notifier.get_history()) do
    if n.level == "warn" or n.level == "error" then list[#list + 1] = n.msg end
  end
  for line in vim.fn.execute("messages"):gmatch("[^\n]+") do
    if line:find("E%d+:") or line:find("^Error") then list[#list + 1] = line end
  end
  return vim.tbl_filter(function(m)
    for _, text in ipairs(EXPECTED) do
      if m:find(text, 1, true) then return false end
    end
    return true
  end, list)
end

--- What the keymap picker says of `lhs`: "STATUS origin", and its item.
local function listed(lhs, mode, buflocal)
  for _, item in ipairs(require("noethervim.inspect.keys").collect(0)) do
    if item.mode == mode and vim.keycode(item.lhs) == vim.keycode(lhs) and item.buflocal == buflocal then
      return item.status .. " " .. item.origin, item
    end
  end
end

--- The file and line a site names, as "file.lua: text of the line".
local function at(site)
  if not (site and site.file and site.line) then return site end
  return vim.fs.basename(site.file) .. ": " .. vim.trim(vim.fn.readfile(site.file)[site.line])
end

local function picker_keys()
  local source = require("noethervim.inspect.source")
  is("KEYS-CORE", listed("<C-w>t", "n"), "CORE core", "the picker: a key left alone")
  is("KEYS-OVER", listed("ZS", "n"), "OVERRIDE user", "the picker: a key yours replaced")
  local _, over = listed("ZS", "n")
  is("KEYS-WAS", over and over.was, "quit all", "and what it did before")
  if over then source.jump_original(over) end
  check("KEYS-WAS-AT", vim.fn.expand("%:t") == "keymaps.lua" and vim.api.nvim_get_current_line():find('"ZS", "<cmd>qa', 1, true) ~= nil,
    "and NoetherVim's own line opens", vim.fn.expand("%") .. ": " .. vim.api.nvim_get_current_line())
  vim.cmd.edit("a.lua")
  is("KEYS-LATE", listed("ZA", "n"), "OVERRIDE user", "the picker: a key yours replaced after startup")
  is("KEYS-LAZY", listed("ZW", "n"), "OVERRIDE user", "the picker: a key your lazy.nvim keys replaced")
  is("KEYS-NVIM", listed("<leader>zr", "n"), "USER user", "the picker: a key of yours that runs Neovim's function")
  is("KEYS-BUF", listed("af", "x"), "USER user", "the picker: a global key over a buffer row is not an override")
  is("KEYS-DEL", listed("<C-w>u", "n"), "DELETED core", "the picker: a key yours deleted")
  local status, item = listed("<C-w><C-o>", "n")
  is("KEYS-OFF", status, "DELETED core", "the picker: a key off with { lhs, false }")
  is("KEYS-OFF-AT", at(item and source.deletion(item)), 'overrides.lua: { "<C-w><C-o>", false },',
    "and the line of yours that switches it off")

  -- A plugin's mapping over NoetherVim's.
  local chunk = assert(loadstring("return function() end", "@" .. vim.fn.stdpath("data") .. "/lazy/oil.nvim/lua/x.lua"))
  local kept = vim.fn.maparg("<C-w>t", "n", false, true)
  vim.keymap.set("n", "<C-w>t", chunk())
  is("KEYS-PLUGIN", listed("<C-w>t", "n"), "REPLACED oil.nvim", "the picker: a key a plugin replaced, and which")
  vim.fn.mapset("n", false, kept)

  is("KEY-TERM-EXIT", vim.fn.maparg("<C-[><C-[>", "t"), vim.fn.maparg("<Esc><Esc>", "t"),
    "<C-[><C-[> leaves terminal mode too, where the terminal tells it from <Esc>")

  -- A Lua mapping's number is new each time it is set.
  local function rhs() return (vim.fn.maparg("n", "n"):gsub("<Lua %d+", "<Lua")) end
  local before, was = listed("n", "n"), rhs()
  vim.api.nvim_feedkeys("[oN", "mx", false)
  is("KEYS-SWAP", listed("n", "n"), "CORE core", "the picker: a key a toggle of NoetherVim's replaced")
  is("KEYS-SWAP-AT", vim.fn.maparg("n", "n") .. " " .. vim.fs.basename((source.locate("n", "n") or {}).file or "?"),
    "nzz options.lua", "and its jump goes to the toggle")
  vim.api.nvim_feedkeys("]oN", "mx", false)
  is("KEYS-BACK", (listed("n", "n")) .. " " .. rhs(), before .. " " .. was,
    "the toggle puts back the key and its record")
end

--- A language server in this process, for the keys that wait for one.
local function picker_lsp()
  vim.lsp.start({ name = "sentinel", cmd = function()
    return {
      request = function(method, _, cb)
        cb(nil, method == "initialize" and { capabilities = { renameProvider = true } } or nil)
        return true, 1
      end,
      notify = function() return true end,
      is_closing = function() return false end,
      terminate = function() end,
    }
  end })
  vim.wait(2000, function() return #vim.tbl_keys(vim.b.noethervim_lsp_rows or {}) > 0 end)
  local key = vim.tbl_values(vim.b.noethervim_lsp_rows or {})[1] or { "n", "?" }
  is("KEYS-LSP", listed(key[2], key[1], true), "CORE core", "the picker: a key a language server brings")
  local client, before = vim.lsp.get_clients({ name = "sentinel" })[1], desc("gd", "n")
  vim.lsp.handlers["client/registerCapability"](nil,
    { registrations = { { id = "1", method = "textDocument/definition" } } }, { client_id = client.id })
  is("KEYS-LSP-LATE", tostring(before) .. ", " .. tostring(desc("gd", "n")), "nil, [g]o to [d]efinition",
    "a key whose method the server names after attaching")
end

--- `line` in the current buffer after typing `keys` with the cursor on `col`.
local function typed(line, col, keys)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
  vim.api.nvim_win_set_cursor(0, { 1, col })
  vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
  return vim.api.nvim_get_current_line()
end

--- <C-a> in markdown: its own rules, and the default ones.
local function markdown_keys()
  vim.cmd.edit("note.md")
  is("MD-HEADING", typed("# Title", 0, "<C-a>"), "## Title", "<C-a> on a markdown heading lowers it a level")
  is("MD-DATE", typed("Due 2027-01-31", 0, "<C-a>"), "Due 2027-02-01", "<C-a> still knows a date in markdown")

  is("MD-CR", typed("- [ ] buy 3 eggs", 8, "<CR>"), "- [x] buy 3 eggs", "<CR> checks a box from anywhere on its line")
  is("MD-CR-CURSOR", vim.api.nvim_win_get_cursor(0)[2], 8, "and the cursor stays where it was")
  is("MD-CR-OFF", typed("  2. [X] done", 0, "<CR>"), "  2. [ ] done", "<CR> unchecks one, in a nested numbered list")
  is("MD-CA", typed("- [ ] eggs", 9, "<C-a>"), "- [x] eggs", "<C-a> checks a box")
  is("MD-CA-NUM", typed("- [ ] buy 3 eggs", 6, "<C-a>"), "- [ ] buy 4 eggs", "<C-a> prefers the number ahead of the cursor")
  is("MD-LINK", typed("- [x](url)", 0, "<CR>"), "- [x](url)", "a link is not a checkbox")

  local function all(lines, keys)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
    return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|")
  end
  is("MD-DOT", all({ "- [ ] a", "- [ ] b" }, "<CR>j."), "- [x] a|- [x] b", "`.` repeats it on another line")
  is("MD-RANGE", all({ "- [ ] a", "- [x] b" }, "Vj<C-a>"), "- [x] a|- [ ] b", "<C-a> over a selection toggles each")
  all({ "- a", "  b" }, "<CR>")
  is("MD-CR-PLAIN", table.concat(vim.api.nvim_win_get_cursor(0), ","), "2,2", "<CR> on any other line is Vim's")
  vim.cmd("edit!")
end

local cases = {}

function cases.start()
  -- Before the UI is up: a file on the command line asks for its server then.
  check("LSP-PATH", (vim.env.PATH or ""):find("/mason/bin", 1, true) ~= nil,
    "Mason's servers are on PATH before the first file", vim.env.PATH)
  ui_enter()
  local list = unexpected()
  check("START", #list == 0, "a start with no user files says nothing", list)

  markdown_keys()

  -- The bars, as the first draw has them.
  local source = vim.api.nvim_get_runtime_file("lua/noethervim/bundles/languages/rust.lua", false)[1]
  vim.cmd.edit(source)
  require("noethervim.inspect.locked").mark(0, source)
  local bar = vim.api.nvim_eval_statusline(vim.wo.winbar, { use_winbar = true, maxwidth = 200 }).str
  check("BAR-BUNDLE", bar:find("rust: off", 1, true) and bar:find("Enable", 1, true) and bar:find("Override", 1, true),
    "a bundle's source says what can be done with it", bar)
  for i = 1, 12 do vim.cmd.tabnew("some-file-" .. i .. ".txt") end
  bar = vim.api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true, maxwidth = 200 }).str
  check("BAR-TABS", bar:find("‹", 1, true) and bar:find("13 tabs", 1, true), "tabs that do not fit are counted", bar)
  vim.cmd("silent! tabonly!")

  -- A terminal in a buffer nobody is looking at (neotest's output).
  vim.cmd.enew()
  vim.api.nvim_open_term(vim.api.nvim_create_buf(false, true), {})
  vim.api.nvim_buf_call(vim.api.nvim_create_buf(false, true), function()
    vim.api.nvim_open_term(0, {})
  end)
  vim.api.nvim_feedkeys("0", "nx", false)
  vim.wait(200, function() return vim.g.sentinel_insert end)
  check("TERM-HIDDEN", not vim.g.sentinel_insert, "a hidden terminal does not start Insert mode", vim.g.sentinel_insert)

  -- A documented key whose bundle is off.
  local function press(keys)
    vim.cmd.enew({ bang = true })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "const x = 1", "second" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
    return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|")
  end
  local edited = {}
  for _, keys in ipairs({ "<leader>rf", "<leader>rp", "<leader>tt", "<leader>tf", "<leader>td", "<leader>dd", "<leader>db", "<leader>dc" }) do
    if press(keys) ~= "const x = 1|second" then edited[#edited + 1] = keys end
  end
  check("KEY-OFF-BUNDLE", #edited == 0, "a key whose bundle is off does not edit the buffer", edited)
  local note = desc("<leader>td", "n") or ""
  check("KEY-OFF-SAYS", note:find("test", 1, true) and note:find("debug", 1, true),
    "and its description names the bundles it needs", note)
  is("KEY-FORMAT", desc("<leader>ff", "n"), "format buffer", "the format key without a language server")
  vim.cmd("silent! %bwipeout!")

  local path, seen = vim.fn.tempname(), 0
  vim.fn.writefile({ "one" }, path)
  vim.cmd.edit(path)
  vim.api.nvim_create_autocmd("FileChangedShell", { callback = function() seen = seen + 1 end })
  vim.fn.delete(path)
  vim.cmd.checktime()
  vim.wait(1000, function() return false end)
  -- Entering a buffer, resting the cursor and Neovim's own file watcher each
  -- check once, how many depending on the system; the loop was ten a second.
  check("CHECKTIME", seen >= 1 and seen <= 5, "a file deleted from disk is not checked over and over", seen)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "mine" })
  vim.fn.writefile({ "theirs" }, path)
  vim.cmd.checktime()
  check("FILE-BACK", vim.b.noethervim_out_of_sync and not vim.b.noethervim_file_missing,
    "a deleted file that comes back is no longer called deleted", { vim.b.noethervim_out_of_sync, vim.b.noethervim_file_missing })
end

--- Every global mapping, by mode and key.
local function global_maps()
  local maps = {}
  for _, mode in ipairs({ "n", "x", "s", "o", "i", "c", "t" }) do
    for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do maps[mode .. " " .. m.lhs] = m end
  end
  return maps
end

function cases.bundles()
  ui_enter()
  local before = global_maps()
  load_all()
  local dead, typed, taken = {}, {}, {}
  local after = global_maps()
  for id, m in pairs(after) do
    local cmd = (m.rhs or ""):match("^<[Cc][Mm][Dd]>%s*(%u%w*)")
    -- `:Cmd7` is `:Cmd` with a count, unless there is a `:Cmd7`.
    if cmd and vim.fn.exists(":" .. cmd) ~= 2 and vim.fn.exists(":" .. cmd:gsub("%d+$", "")) ~= 2 then dead[#dead + 1] = id .. " " .. cmd end
    -- A key that types something, in a mode where typing is the point.
    if id:find("^[st] [^<]") or id:find("^[st] <Space>") then typed[#typed + 1] = id end
  end
  for id, m in pairs(before) do
    local now = (after[id] or {}).desc
    -- lazy.nvim's <Plug> stubs are there to be replaced, and blink.cmp runs
    -- the key it covers whenever its menu is closed.
    if m.desc and now ~= m.desc and not vim.startswith(now or "", "blink.cmp") and not id:find("<Plug>", 1, true) then taken[#taken + 1] = id .. " " .. m.desc end
  end
  check("BUNDLES-CMD", #dead == 0, "every key that runs a command has one to run", dead)
  check("BUNDLES-TYPE", #typed == 0, "no key delays or swallows typing in a terminal or over a selection", typed)
  check("BUNDLES-KEYS", #taken == 0, "no plugin replaces a key when it loads", taken)
  local missed = vim.tbl_keys(require("noethervim.lib.shared.tests").missed)
  check("BUNDLES-PATCH", #missed == 0 and package.loaded["neotest-ctest"] ~= nil, "what NoetherVim corrects in a plugin is still there", missed)
  local list = unexpected()
  check("BUNDLES", #list == 0, "every bundle on and every plugin loaded, without an error", list)
end

function cases.nouser()
  ui_enter()
  local changed = vim.tbl_filter(function(i) return i.status ~= "CORE" end, require("noethervim.inspect.keys").collect(0))
  check("KEYS-NOUSER", #changed == 0, "the picker: nothing changed without user files", changed)
  check("NOUSER", vim.o.scrolloff ~= 11 and desc("j", "n") ~= "MINE" and vim.g.sentinel_spec == nil,
    "NOETHERVIM_NO_USER reads none of the user's files", { vim.o.scrolloff, desc("j", "n"), vim.g.sentinel_spec })
end

function cases.user()
  ui_enter()

  -- Rows in this buffer and in one opened later.
  is("ROW-FIRST", desc("ii", "x"), "inner conditional", "NoetherVim's ii in the first Lua buffer")
  is("KEY-ROW", desc("af", "x"), "MINE", "a global key over a buffer row of NoetherVim's")
  vim.wait(3000, function() return vim.b.gitsigns_head ~= nil end)
  vim.wait(200)
  is("KEY-GIT", desc("]h", "n"), "MINE", "a global key in a buffer git tracks")
  vim.cmd.edit("b.lua")
  is("ROW-SECOND", desc("ii", "x"), "inner conditional", "NoetherVim's ii in the second Lua buffer")

  vim.cmd.edit("note.md")
  is("KEY-CR", desc("<CR>", "n"), "MINE", "a global <CR> over NoetherVim's checkbox key")
  is("FTPLUGIN", vim.bo.textwidth, 33, "after/ftplugin over the writing profile")

  -- Before its plugin loads, when lazy.nvim maps its own key again.
  is("KEYS-AT", at(require("noethervim.inspect.source").locate("n", "\\zo")), 'keymaps.lua: mine("n", "<leader>zo")',
    "a key over your own lazy key is found where it was mapped")

  load_all()
  is("OPTION", vim.o.scrolloff, 11, "an option from lua/options.lua")
  is("KEY", desc("j", "n"), "MINE", "a key from lua/keymaps.lua")
  is("KEY-LATE", desc("<leader>s", "n"), "MINE", "a key NoetherVim maps late")
  is("KEY-SCOPE", desc("]i", "n"), "MINE", "a key snacks maps")
  is("KEY-CUT", desc("<Tab>", "x"), "MINE", "a key LuaSnip maps")
  is("KEY-STANDIN", desc("<leader>tt", "n"), "MINE", "a key of a bundle that is off")
  is("KEY-STANDIN-PREFIX", vim.fn.maparg("<leader>dd", "n"), "", "a shorter key of yours is not made to wait")
  is("KEY-DEL", vim.fn.maparg("<C-w>u", "n"), "", "a key deleted in lua/keymaps.lua")
  is("KEY-OFF", vim.fn.maparg("<C-w><C-o>", "n"), "", "a key switched off with { lhs, false } in a spec")
  is("CMD", (vim.api.nvim_get_commands({}).Redir or {}).definition, "echo 'MINE'", "a command from lua/autocmds.lua")
  is("OPTS", require("oil.config").view_options.show_hidden, true, "opts from lua/plugins reach the plugin")
  is("OPTS-DIAG", (vim.tbl_get(vim.diagnostic.config() or {}, "virtual_text") or {}).prefix, "MINE",
    "opts.diagnostic from lua/plugins")

  local function fg() return vim.api.nvim_get_hl(0, { name = "LspInlayHint", link = false }).fg end
  is("HL", fg(), 0x123456, "a highlight from lua/highlights.lua")
  vim.cmd.colorscheme("gruvbox")
  is("HL-SWITCH", fg(), 0x123456, "a tweak after the colorscheme changes")

  vim.cmd.edit("a.lua")
  picker_keys()
  picker_lsp()
  vim.cmd("silent checkhealth noethervim")
  local lines = {}
  -- Neovim 0.13 writes the report as the checks finish.
  local found = vim.wait(20000, function()
    lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    return vim.iter(lines):any(function(l) return l:find("[n] ZA", 1, true) ~= nil end)
  end)
  check("KEYS-HEALTH", found,
    ":checkhealth lists a key of yours over NoetherVim's", vim.list_slice(lines, 1, 30))

  check("USER-FILES", vim.g.sentinel_end == true, "lua/keymaps.lua ran to its end", vim.g.sentinel_end)
end

vim.api.nvim_create_autocmd("InsertEnter", { callback = function() vim.g.sentinel_insert = true end })

local set = vim.env.SENTINEL_CASES
local function run()
  local ok, err = xpcall(cases[set], debug.traceback)
  if not ok then out[#out + 1] = ("%-12s %-6s the probe raised: %s"):format("RUN", "FAIL", (err:gsub("%s+", " "))) end
  out[#out + 1] = "done " .. set
  vim.fn.writefile(out, vim.env.SENTINEL_RESULTS, "a")
  vim.cmd("qa!")
end
vim.api.nvim_create_autocmd("User", { pattern = "VeryLazy", once = true, callback = function() vim.g.did_very_lazy = true end })
vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = function() vim.schedule(run) end })
