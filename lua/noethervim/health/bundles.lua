--- The bundles that are on, and what each needs installed.

local h = vim.health

--- The bundles that are on, as a set of `<category>.<name>`.
local active_set = require("noethervim.catalog.meta").enabled

local active_bundles

--- Probe one `@requires` entry from a bundle's annotation header.
---
--- `note` requirements cannot be probed from Neovim -- a shared library a
--- plugin links against, "the REPL binary for your language", a vault path.
--- They are reported as info so they stay visible without pretending to a
--- pass/fail they cannot deliver.
---@param bundle string  `<category>.<name>`
---@param r noethervim.BundleRequirement
local function check_requirement(bundle, r)
  local detail = r.why and (r.label .. " -- " .. r.why) or r.label
  local hint = r.install and ("  [" .. r.install .. "]") or ""

  if r.kind == "note" then
    return h.info(("%s: %s%s"):format(bundle, detail, hint))
  end

  local requires = require("noethervim.catalog.requires")
  if requires.present(r) then
    h.ok(("%s: %s"):format(bundle, detail))
  elseif r.optional then
    h.warn(("%s: %s not found (optional)%s"):format(bundle, detail, hint))
  else
    -- Named here whatever `tool_warnings` says: silencing the startup
    -- warning is not the same as the tool being there.
    h.error(("%s: %s not found%s"):format(bundle, detail, hint),
      requires.silenced(r)
        and "Not warned about at startup: tool_warnings in lua/config.lua silences it."
        or nil)
  end
end

-- ── Bundles ──────────────────────────────────────────────────────────
local function active()
  h.start("Active bundles")
  if next(active_bundles) then
    local names = vim.tbl_keys(active_bundles)
    table.sort(names)
    for _, name in ipairs(names) do
      h.ok("noethervim.bundles." .. name)
    end
  else
    h.info("No bundles enabled")
  end
end

-- ── Bundle requirements ─────────────────────────────────────────────
local function requirements()
  -- Read from each active bundle's `@requires` annotation, which is the
  -- single source of truth shared with `:NoetherVim bundles` and the docs
  -- site. Adding a requirement means editing that bundle's header; nothing
  -- is listed here.
  do
    local init = vim.api.nvim_get_runtime_file("lua/noethervim/init.lua", false)[1]
    local root = init and vim.fn.fnamemodify(init, ":h:h:h")
    local keys = vim.tbl_keys(active_bundles)
    table.sort(keys)

    if root and #keys > 0 then
      h.start("Bundle requirements")
      local bundle_meta = require("noethervim.catalog.meta")
      local bundles_dir = root .. "/lua/noethervim/bundles"
      local found_any = false

      for _, key in ipairs(keys) do
        local meta = bundle_meta.get(bundles_dir, key)
        if meta then
          for _, err in ipairs(meta.errors) do h.error(err) end
          for _, req in ipairs(meta.requires) do
            found_any = true
            check_requirement(key, req)
          end
        end
      end

      if not found_any then
        h.ok("no external requirements for the active bundles")
      end
    end
  end
end

-- ── Bundles you copied ───────────────────────────────────────────────
-- A copy still calls NoetherVim's modules, which move between releases. What
-- is gone is otherwise found when a key fails.
local function copied()
  local copies = require("noethervim.catalog.meta").copied()
  if not next(copies) then return end
  h.start("Bundles you run a copy of")
  for key, path in vim.spairs(copies) do
    local gone, seen = {}, {}
    for name in table.concat(vim.fn.readfile(path), "\n"):gmatch("require%s*%(?%s*[\"'](noethervim%.[%w_.-]+)[\"']") do
      if not seen[name] and not vim.loader.find(name)[1] then gone[#gone + 1] = name end
      seen[name] = true
    end
    local short = vim.fn.fnamemodify(path, ":~")
    if #gone == 0 then
      h.ok(("%s: %s"):format(key, short))
    else
      h.error(("%s: %s uses what is no longer there: %s"):format(key, short, table.concat(gone, ", ")),
        { ("Compare it with lua/noethervim/bundles/%s.lua, or delete it and use that one"):format((key:gsub("%.", "/"))) })
    end
  end
end

local M = {}

M.active_set = active_set

function M.check()
  active_bundles = active_set()
  active()
  copied()
  requirements()
end

return M
