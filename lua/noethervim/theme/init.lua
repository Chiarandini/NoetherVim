-- noethervim.theme: the colorscheme, and the highlights you keep across it.
--
-- Public (:help noethervim-api): apply(name), tweak(groups), palette().
-- The rest is NoetherVim's own:
-- Persistence: saves/restores the active colorscheme across sessions.
-- Tweaks: re-applies user highlight overrides when the colorscheme changes.
-- Provenance: records what put the active scheme on screen, so
-- `:checkhealth noethervim` can answer "why isn't my colorscheme applying".

-- vim.api.keyset.highlight is shipped in Neovim's runtime _meta directory,
-- but standalone lua-language-server --check cannot reach a user-specific
-- $VIMRUNTIME path through .luarc.json. IDE users with lazydev or
-- runtime-injected library paths see the real type; CI uses this disable.
---@diagnostic disable: undefined-doc-name

local M = {}
local _file = vim.fn.stdpath("state") .. "/noethervim/colorscheme"
local _tweaks = {} ---@type table<string, vim.api.keyset.highlight>

--- The scheme the distribution ships and pins. `theme/palette.lua` hand-tunes the
--- statusline against it and `theme/highlights.lua` special-cases it twice, so it is
--- also the safe landing spot when a requested scheme cannot be loaded.
M.DEFAULT = "gruvbox"

--- What put the active colorscheme on screen.
---@type "config"|"persisted"|"default"|"fallback"|"call"|nil
M.source = nil

--- Scheme named in `lua/config.lua` that could not be loaded.
---@type string|nil
M.missing = nil

--- Previously persisted pick whose plugin is no longer installed. Kept on
--- disk rather than deleted: disabling the colorscheme bundle for one session
--- should not destroy the choice made in the last one.
---@type string|nil
M.dropped = nil

--- Put the plugin that provides `scheme` on the runtimepath, then apply it.
---
--- `:colorscheme` reaches a lazy-loaded theme through `ColorSchemePre`, which
--- lazy.nvim answers by loading the plugin that owns the scheme. Autocommands
--- do not nest, so when this runs from inside one that event never fires: the
--- theme stays off the runtimepath and the command fails with nothing to show
--- for it but `v:errmsg`. `nvim <dir>` arrives here exactly that way, because
--- painting the directory listing pumps the event loop mid-startup and setup()
--- can be re-entered from inside an autocommand. Loading the plugin up front
--- makes the outcome the same in every context.
---
--- Resolving `colors/` is then the test of whether the scheme exists, because
--- the command's own exit status is not one: inside an autocommand a
--- `:colorscheme` that failed still reports success.
---@param scheme string
---@return boolean applied
local function load_scheme(scheme)
  local ok, loader = pcall(require, "lazy.core.loader")
  if ok then pcall(loader.colorscheme, scheme) end

  local found = #vim.api.nvim_get_runtime_file("colors/" .. scheme .. ".lua", false) > 0
    or #vim.api.nvim_get_runtime_file("colors/" .. scheme .. ".vim", false) > 0
  return found and pcall(vim.cmd.colorscheme, scheme)
end

-- ── Persistence ─────────────────────────────────────────────────────────────

local _configured ---@type string? `colorscheme` in lua/config.lua

--- The pick, and what lua/config.lua asked for when it was made. Without
--- your files there is no telling what that is, so it is left out.
local function save(name)
  local lines = { name }
  if not require("noethervim.config").user_off() then lines[2] = _configured or "" end
  require("noethervim.util").write_state(_file, lines)
end

local function load()
  local f = io.open(_file, "r")
  if not f then return nil end
  local name, configured = f:read("*l"), f:read("*l")
  f:close()
  if name == "" then name = nil end
  return name, configured
end

--- Restore the saved pick, unless `colorscheme` in lua/config.lua has been
--- changed since: then that is the later choice, and the pick is dropped.
---@param configured? string `colorscheme` in lua/config.lua
function M.setup_persistence(configured)
  _configured = configured
  -- Restore immediately (setup() runs after VimEnter, so a deferred
  -- VimEnter autocmd would never fire).
  local saved, before = load()
  if saved and configured and before and before ~= configured then
    os.remove(_file)
  elseif saved then
    if not before then save(saved) end
    if load_scheme(saved) then
      M.source = "persisted"
    else
      M.dropped = saved
    end
  end

  -- Arm saving only once setup has finished. Every ColorScheme event fired
  -- during startup is distro-driven (the configured scheme, or the fallback
  -- after a failed load); recording those would overwrite the user's pick
  -- with a scheme they never chose.
  vim.schedule(function()
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("noethervim_colorscheme", { clear = true }),
      callback = function(args) save(args.match) end,
    })
  end)
end

-- ── Applying ────────────────────────────────────────────────────────────────

--- Apply `scheme`, reporting failure instead of swallowing it. A colorscheme
--- that is named but not installed otherwise leaves Neovim on its built-in
--- default with no signal at all, which reads as "my config file is ignored".
--- A lazy-loaded theme is loaded first, and your tweaks survive the switch.
---@param scheme string
---@param source? "config"|"default" what asked for it; omitted from your code
function M.apply(scheme, source)
  if load_scheme(scheme) then
    M.source = source or "call"
    return
  end

  M.missing = scheme
  -- With plugins missing, setup() has said so once, and the scheme's plugin
  -- is likely one of them.
  if (require("noethervim")._missing or 0) == 0 then
    vim.notify(("colorscheme %q is not installed: %s"):format(scheme, M.missing_remedy()), vim.log.levels.WARN)
  end

  if scheme ~= M.DEFAULT and load_scheme(M.DEFAULT) then
    M.source = "fallback"
  end
end

--- What to do about a scheme that is not installed. When lazy.nvim has
--- plugins it could not install (offline on a first launch, an interrupted
--- install), the scheme's plugin is likely one of them.
---@return string
function M.missing_remedy()
  local missing = 0
  for _, p in pairs(require("lazy.core.config").plugins) do
    if not p._.installed then missing = missing + 1 end
  end
  if missing > 0 then
    return ("%s not installed (an install failed or was cut short); `:Lazy install` retries.")
      :format(missing == 1 and "a plugin is" or (missing .. " plugins are"))
  end
  return "enable the ui.colorscheme bundle, or add the plugin to lua/plugins/."
end

---readable account of the active scheme and what set it.
--- Reported by `:checkhealth noethervim`.
---@return string
function M.status()
  local from = ({
    config    = "colorscheme in lua/config.lua",
    persisted = "picked interactively; overrides lua/config.lua",
    default   = "distribution default",
    fallback  = "distribution default, after the requested scheme failed to load",
    call      = "applied by noethervim.theme.apply()",
  })[M.source] or "not set by NoetherVim"
  return (vim.g.colors_name or "(Neovim built-in default)") .. " -- " .. from
end

--- Title for the colorscheme picker (SearchLeader+C). Without the
--- ui.colorscheme bundle the picker holds gruvbox plus Neovim's built-ins,
--- and this keymap is exactly where the intent to change themes is expressed,
--- so it is the right place to say where the rest live.
---@return string
function M.picker_title()
  local ok, lazy_cfg = pcall(require, "lazy.core.config")
  if ok and lazy_cfg.spec and lazy_cfg.spec.modules then
    for _, mod in ipairs(lazy_cfg.spec.modules) do
      if mod == "noethervim.bundles.ui.colorscheme" then return "Colorschemes" end
    end
  end
  return "Colorschemes (9 more in the ui.colorscheme bundle)"
end

--- Every colorscheme that could be applied right now, installed or not yet
--- loaded.
---
--- `getcompletion("", "color")` is not enough: lazy.nvim keeps a plugin off
--- the runtimepath until something loads it, so a theme from the
--- ui.colorscheme bundle is invisible until you open the picker once. That
--- makes the answer depend on what you happen to have done this session,
--- which is the worst property a list of choices can have.
---
--- lazy exposes the unloaded paths, and globbing `colors/` across both is
--- what its own pickers do, so this agrees with `SearchLeader+C` by
--- construction.
--- Sorted and de-duplicated.
---@return string[] names
function M.list()
  local rtp = vim.o.runtimepath
  local ok, lazy_util = pcall(require, "lazy.core.util")
  if ok then
    rtp = rtp .. "," .. table.concat(lazy_util.get_unloaded_rtp(""), ",")
  end

  local seen, names = {}, {}
  for _, file in ipairs(vim.fn.globpath(rtp, "colors/*", false, true)) do
    local ext = file:match("%.(%w+)$")
    if ext == "vim" or ext == "lua" then
      local name = vim.fn.fnamemodify(file, ":t:r")
      if not seen[name] then
        seen[name] = true
        names[#names + 1] = name
      end
    end
  end
  table.sort(names)
  return names
end

-- ── Highlight tweaks ────────────────────────────────────────────────────────

local function apply_tweaks()
  for group, hl in pairs(_tweaks) do
    vim.api.nvim_set_hl(0, group, hl)
  end
end

--- Register highlight overrides that persist across colorscheme changes.
--- Call from lua/highlights.lua or anywhere after setup.
---@param tweaks table<string, vim.api.keyset.highlight>
function M.tweak(tweaks)
  _tweaks = vim.tbl_deep_extend("force", _tweaks, tweaks)
  apply_tweaks()
end

local palette ---@type table<string, string>?

-- Registered when this module loads, at the head of setup(), so it runs
-- before any ColorScheme handler that asks for the new palette.
vim.api.nvim_create_autocmd("ColorScheme", {
  group    = vim.api.nvim_create_augroup("noethervim.theme.palette", { clear = true }),
  callback = function() palette = nil end,
})

--- The color table NoetherVim's statusline draws with, resolved for the
--- active colorscheme: hand-tuned for gruvbox, derived from highlight
--- groups for any other. Keys: theme/palette.lua. Resolved once per
--- colorscheme, so a statusline segment can ask on every redraw; treat the
--- table as read-only.
---@return table<string, string>
function M.palette()
  palette = palette or require("noethervim.theme.palette").resolve()
  return palette
end

--- Re-apply the tweaks on every colorscheme change from now on, and the ones
--- made so far now.
function M.setup_tweaks()
  apply_tweaks()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("noethervim_hl_tweaks", { clear = true }),
    callback = apply_tweaks,
  })
end

return M
