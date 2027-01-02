--- The environment a Python buffer uses, as the python bundle shows and
--- applies it. noethervim.languages.python.project finds it; this names it in the statusline,
--- hands it to the tests, and tells the language server when it changes.
---
--- While the server cannot resolve imports and no environment is in use, the
--- segment says `no venv` instead: the server reports every imported name as
--- undefined and never the cause. That imports are missing is its own report
--- (basedpyright and pyright share the code), not a search of ours.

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
    -- The second is for a module the server has type stubs of its own for.
    if d.code == "reportMissingImports" or d.code == "reportMissingModuleSource" then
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

---@param buf integer
---@return noethervim.Python
local function python_of(buf)
  return require("noethervim.languages.python.project").find(vim.api.nvim_buf_get_name(buf))
end

--- Whether some environment is in use for `buf`. An import still missing
--- then is a package to install, which the server's message already says.
---@param buf integer
---@return boolean
local function in_use(buf)
  if python_of(buf).env then return true end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if client.root_dir and configured(client.root_dir) then return true end
  end
  return false
end

--- The interpreter picked with :VenvSelect for the project of `path`, in
--- this session or an earlier one. venv-selector notes it on the buffer it
--- was picked in, so the project's other files are found through that one.
---@param path string
---@return string?
function M.picked(path)
  local project = require("noethervim.project")
  local function root_of(name)
    return project.up(name, require("noethervim.languages.python.project").PYTHON) or project.dir(name)
  end
  local root = root_of(path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local python = vim.b[buf].venv_selector_last_python
    if type(python) == "string" and python ~= "" then
      local name = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
      if name == path or root_of(name) == root then return python end
    end
  end
end

--- The command neotest-python starts Python with. Asked from neotest's own
--- tasks, which may be off the main loop.
---@param root string
---@return string[]
function M.command(root)
  require("nio").scheduler()
  return { require("noethervim.languages.python.project").find(root).exe }
end

-- ── The language server ──────────────────────────────────────────────

--- Tell the servers of `buf` which Python its project uses, when that is
--- not the one they have: an environment made after they started, or one
--- poetry has only now named. A `pythonPath` in your after/lsp/ stays, unless
--- you pick another with :VenvSelect.
---@param buf integer
local function tell(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  require("noethervim.languages.python.project").find_async(vim.api.nvim_buf_get_name(buf), function(python)
    if not python.env or not vim.api.nvim_buf_is_valid(buf) then return end
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
      if client.name == "basedpyright" or client.name == "pyright" then
        local now = vim.tbl_get(client.settings or {}, "python", "pythonPath")
        local yours = vim.tbl_get(vim.lsp.config[client.name] or {}, "settings", "python", "pythonPath")
        if now ~= python.exe and (not yours or python.source == "picked") then
          client.settings = vim.tbl_deep_extend("force", client.settings or {}, { python = { pythonPath = python.exe } })
          client:notify("workspace/didChangeConfiguration", { settings = client.settings })
        end
      end
    end
  end)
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

local lacking = {} ---@type table<integer, true> buffers whose imports are missing for want of an environment
local waiting = {} ---@type table<integer, true> buffers with a check due
local names = {} ---@type table<integer, string|false> the environment's name, by buffer; false: the project has yet to make it

---@param buf integer
local function rename(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "python" or vim.bo[buf].buftype ~= "" then return end
  require("noethervim.languages.python.project").find_async(vim.api.nvim_buf_get_name(buf), function(python)
    local name = python.env and python.name or nil ---@type string|false|nil
    -- A tool that always keeps an environment (uv, poetry, ...), and none
    -- there. With only a requirements.txt it may be meant, so that waits for
    -- an import to be missing.
    if not name and python.missing and python.manager ~= "pip" and python.manager ~= "conda"
      and python.manager ~= "hatch" then name = false end
    if names[buf] ~= name then
      names[buf] = name
      vim.cmd.redrawstatus({ bang = true })
    end
  end)
  tell(buf)
end

---@param buf integer
local function update(buf)
  if #unresolved(buf) == 0 then
    lacking[buf] = nil
  elseif not waiting[buf] then
    waiting[buf] = true
    vim.defer_fn(function()
      waiting[buf] = nil
      local now = vim.api.nvim_buf_is_valid(buf) and M.missing(buf) ~= nil or nil
      if lacking[buf] ~= now then
        lacking[buf] = now
        vim.cmd.redrawstatus({ bang = true })
      end
    end, SETTLE_MS)
  end
end

local watching = false

--- Follow the server's reports, and look for the environment again where
--- one can have appeared: coming back to the file, to Neovim, or from a
--- terminal. From the first draw in a Python buffer on.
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
  vim.api.nvim_create_autocmd({ "BufEnter", "FocusGained", "LspAttach", "ShellCmdPost" }, {
    group = group,
    desc = "noethervim: notice a Python environment made or picked since",
    callback = function(ev) vim.schedule(function() rename(ev.buf) end) end,
  })
  vim.api.nvim_create_autocmd("TermLeave", {
    group = group,
    callback = function()
      vim.schedule(function()
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do rename(vim.api.nvim_win_get_buf(win)) end
      end)
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev) lacking[ev.buf], names[ev.buf] = nil, nil end,
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].filetype == "python" then
      update(buf)
      vim.schedule(function() rename(buf) end)
    end
  end
end

---@param ctx noethervim.SegmentCtx
---@return { [1]: string, [2]: string? }[]?
function M.segment(ctx)
  if not watching then watch() end
  if lacking[ctx.buf] or names[ctx.buf] == false then return { { "no venv", "DiagnosticWarn" } } end
  return names[ctx.buf] and { { names[ctx.buf] } } or nil
end

--- What a click on the segment opens: what is missing, or the picker.
---@param ctx noethervim.SegmentCtx
function M.explain(ctx)
  local modules = M.missing(ctx.buf)
  local python = python_of(ctx.buf)
  if not modules and not python.missing then return vim.cmd("VenvSelect") end
  local notice = require("noethervim.util.notice")
  local width = math.min(64, vim.o.columns - 8)
  local lines = {}
  if modules then
    lines = notice.wrap("Not found: " .. table.concat(modules, ", ") .. ".", width)
    lines[#lines + 1] = ""
  end
  vim.list_extend(lines, notice.wrap("This project has no virtual environment in use."
    .. (python.manager == "uv" and " `uv sync` creates one." or ""), width))
  vim.list_extend(lines, { "", "<CR>   choose an existing one", "<Esc>  close" })
  notice.float({
    lines = lines,
    width = width,
    keys = { { "<CR>", function() vim.cmd("VenvSelect") end, desc = "pick an environment" } },
  })
end

return M
