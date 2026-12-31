-- The checks tests/sentinel/run.sh runs, inside the Neovim under test. They
-- read effective values, never NoetherVim's modules.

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

local cases = {}

function cases.start()
  -- Before the UI is up: a file on the command line asks for its server then.
  check("LSP-PATH", (vim.env.PATH or ""):find("/mason/bin", 1, true) ~= nil,
    "Mason's servers are on PATH before the first file", vim.env.PATH)
  ui_enter()
  local list = unexpected()
  check("START", #list == 0, "a start with no user files says nothing", list)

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
  local list = unexpected()
  check("BUNDLES", #list == 0, "every bundle on and every plugin loaded, without an error", list)
end

function cases.nouser()
  ui_enter()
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
  is("FTPLUGIN", vim.bo.textwidth, 33, "after/ftplugin over the writing profile")

  load_all()
  is("OPTION", vim.o.scrolloff, 11, "an option from lua/options.lua")
  is("KEY", desc("j", "n"), "MINE", "a key from lua/keymaps.lua")
  is("KEY-LATE", desc("<leader>s", "n"), "MINE", "a key NoetherVim maps late")
  is("KEY-SCOPE", desc("]i", "n"), "MINE", "a key snacks maps")
  is("KEY-CUT", desc("<Tab>", "x"), "MINE", "a key LuaSnip maps")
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

  check("USER-FILES", vim.g.sentinel_end == true, "lua/keymaps.lua ran to its end", vim.g.sentinel_end)
end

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
