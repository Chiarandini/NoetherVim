--- Imports the language server cannot resolve in a Python buffer no virtual
--- environment is in use for: the `python.env` statusline segment, and what
--- :checkhealth noethervim says about it.
---
--- The server then reports every imported name as undefined and never the
--- cause. This names the cause, only while it holds. It chooses no
--- environment and remembers nothing: which one a project uses is for the
--- user to say, once, with :VenvSelect.
---
--- That imports are missing is the server's own report (basedpyright and
--- pyright share the code), not a search of ours.

local M = {}

--- How long the server's report has to stand before the segment shows.
--- venv-selector brings a remembered environment back about a second after
--- a file opens, and restarts the server with it.
local SETTLE_MS = 2000

--- The modules reported missing in `buf`, in order, each once.
---@param buf integer
---@return string[]
local function unresolved(buf)
  local out, seen = {}, {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    if d.code == "reportMissingImports" then
      local name = d.message:match('"(.-)"') or d.message
      if not seen[name] then
        seen[name] = true
        out[#out + 1] = name
      end
    end
  end
  return out
end

--- Whether the project's own type-checker settings name an environment.
---@param root string
---@return boolean
local function configured(root)
  for file, pattern in pairs({
    ["pyrightconfig.json"] = '"venv"%s*:',
    ["pyproject.toml"]     = "\n%s*venv%s*=",
  }) do
    local ok, text = pcall(vim.fn.readblob, vim.fs.joinpath(root, file))
    if ok and ("\n" .. text):find(pattern) then return true end
  end
  return false
end

--- Whether some environment is in use for `buf`. An import still missing
--- then is a package to install, which the server's message already says.
---@param buf integer
---@return boolean
local function in_use(buf)
  if (vim.env.VIRTUAL_ENV or "") ~= "" or (vim.env.CONDA_PREFIX or "") ~= "" then return true end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if vim.tbl_get(client, "settings", "python", "pythonPath") then return true end
    local root = client.root_dir
    -- .venv is the one name basedpyright looks for by itself.
    if root and (vim.uv.fs_stat(vim.fs.joinpath(root, ".venv")) or configured(root)) then
      return true
    end
  end
  return false
end

--- The modules `buf` cannot import for want of an environment; nil when
--- there are none, or when an environment is in use.
---@param buf integer
---@return string[]?
function M.missing(buf)
  local modules = unresolved(buf)
  if #modules == 0 or in_use(buf) then return nil end
  return modules
end

-- ── The segment ──────────────────────────────────────────────────────

local shown = {} ---@type table<integer, true> buffers the segment shows in
local waiting = {} ---@type table<integer, true> buffers with a check due

---@param buf integer
local function update(buf)
  if #unresolved(buf) == 0 then
    shown[buf] = nil
  elseif not waiting[buf] then
    waiting[buf] = true
    vim.defer_fn(function()
      waiting[buf] = nil
      local now = vim.api.nvim_buf_is_valid(buf) and M.missing(buf) ~= nil or nil
      if shown[buf] ~= now then
        shown[buf] = now
        vim.cmd.redrawstatus({ bang = true })
      end
    end, SETTLE_MS)
  end
end

local watching = false

--- Follow the server's reports, from the first draw in a Python buffer on.
local function watch()
  watching = true
  local group = vim.api.nvim_create_augroup("noethervim.python.env", { clear = true })
  vim.api.nvim_create_autocmd("DiagnosticChanged", {
    group = group,
    desc = "noethervim: notice imports missing for want of an environment",
    callback = function(ev)
      if vim.bo[ev.buf].filetype == "python" then update(ev.buf) end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev) shown[ev.buf] = nil end,
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].filetype == "python" then update(buf) end
  end
end

---@param ctx noethervim.SegmentCtx
---@return string?
function M.segment(ctx)
  if not watching then watch() end
  return shown[ctx.buf] and "no venv" or nil
end

--- What a click on the segment opens.
---@param ctx noethervim.SegmentCtx
function M.explain(ctx)
  local modules = M.missing(ctx.buf)
  if not modules then return end
  local notice = require("noethervim.util.notice")
  local width = math.min(64, vim.o.columns - 8)
  local lines = notice.wrap("The language server cannot find: " .. table.concat(modules, ", ") .. ".", width)
  lines[#lines + 1] = ""
  vim.list_extend(lines, notice.wrap(
    "No virtual environment is in use here. If these are installed in one, "
    .. "pick it: the choice is remembered for this project.", width))
  vim.list_extend(lines, { "", "<CR>   :VenvSelect", "<Esc>  close" })
  notice.float({
    lines = lines,
    width = width,
    keys = { { "<CR>", function() vim.cmd("VenvSelect") end, desc = "pick an environment" } },
  })
end

return M
