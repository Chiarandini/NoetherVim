-- The checks tests/sentinel/run.sh runs, inside the Neovim under test. They
-- read effective values, never NoetherVim's modules.

-- Known defects, by check. Delete a line with the fix.
local KNOWN = {
  ["KEY-LATE"]    = "commands.lua maps <leader>s after the user's files",
  ["KEY-DEL"]     = "commands.lua maps <C-w>u after the user's files",
  ["CMD"]         = "commands.lua creates :Redir after the user's files",
  ["KEY-GIT"]     = "gitsigns maps ]h itself, in the buffer",
  ["KEY-SCOPE"]   = "snacks maps ]i itself at VeryLazy",
  ["KEY-CUT"]     = "LuaSnip maps Visual <Tab> itself when it loads",
  ["OPTS-DIAG"]   = "diagnostics.lua sets virtual_text after the merged opts",
  ["HL-SWITCH"]   = "tweaks are applied before NoetherVim's own highlights",
  ["ROW-SECOND"]  = "core plugins are taken for the user's own",
}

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
  ui_enter()
  local list = unexpected()
  check("START", #list == 0, "a start with no user files says nothing", list)
end

function cases.bundles()
  ui_enter()
  load_all()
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
