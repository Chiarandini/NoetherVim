--- The Java language server: finding it, installing it, and knowing when it
--- has read the project.

local M = {}

M.REMEDY = vim.fn.has("mac") == 1 and "`brew install jdtls` installs it too."
  or "It can also be unpacked by hand, with its bin/ directory on PATH: https://download.eclipse.org/jdtls/milestones/"

--- Mason's jdtls, or one on PATH.
---@return string?
function M.exe()
  local mason = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin", "jdtls")
  local exe = vim.fn.executable(mason) == 1 and mason or vim.fn.exepath("jdtls")
  return exe ~= "" and exe or nil
end

local function say(text, level)
  vim.notify(text, level or vim.log.levels.WARN, { title = "Java", id = "noethervim-jdtls" })
end

--- Point Mason's recipe at the release of the version it names. The recipe
--- asks for a nightly build, which Eclipse deletes after a while; until the
--- recipe moves on, the server cannot be installed from it.
---@param pkg table
---@param done fun(changed: boolean)
local function use_release(pkg, done)
  local source = pkg.spec.source or {}
  local version = (source.id or ""):match("@v?([%d.]+)$")
  if not version then return done(false) end
  local base = ("https://download.eclipse.org/jdtls/milestones/%s/"):format(version)
  vim.net.request(base .. "latest.txt", {}, vim.schedule_wrap(function(err, res)
    local file = not err and res and vim.trim(res.body or "") or ""
    if not file:find("^jdt%-language%-server%-[%w.-]+%.tar%.gz$") then return done(false) end
    local changed = false
    for _, download in ipairs(source.download or {}) do
      for name, url in pairs(download.files or {}) do
        if url:find("/jdtls/snapshots/", 1, true) then
          download.files[name], changed = base .. file, true
        end
      end
    end
    done(changed)
  end))
end

local asked = false

--- Install the server through Mason, once a session. It starts when it is
--- there (M.on_install), whoever installed it.
function M.install()
  if asked then return end
  asked = true
  require("noethervim.util.mason_install").asked.jdtls = true
  local ok, registry = pcall(require, "mason-registry")
  if vim.g.noethervim_auto_install == false or not ok then
    return say("The Java language server, jdtls, is not installed. " .. M.REMEDY)
  end
  registry.refresh(vim.schedule_wrap(function()
    local found, pkg = pcall(registry.get_package, "jdtls")
    if not found then return say("The Java language server, jdtls, is not in Mason's list. " .. M.REMEDY) end
    if pkg:is_installing() then return end
    say("Installing the Java language server (about 50 MB).", vim.log.levels.INFO)
    local function failed()
      say("Could not install the Java language server (`:MasonLog` says why). The next start tries again. " .. M.REMEDY)
    end
    pkg:install({}, vim.schedule_wrap(function(success)
      if success then return end
      use_release(pkg, function(changed)
        if not changed then return failed() end
        pkg:install({}, vim.schedule_wrap(function(again) if not again then failed() end end))
      end)
    end))
  end))
end

--- Call `start` when Mason has installed the server, or the debugger's jars:
--- the server reads those only when it starts, so a running one is stopped
--- first.
---@param start fun()
function M.on_install(start)
  local ok, registry = pcall(require, "mason-registry")
  if not ok then return end
  local names = { "jdtls", "java-debug-adapter", "java-test" }
  local function restart()
    local clients = vim.lsp.get_clients({ name = "jdtls" })
    for _, client in ipairs(clients) do client:stop() end
    local function when_stopped(tries)
      for _, client in ipairs(clients) do
        if not client:is_stopped() and tries > 0 then
          if tries == 1 then client:stop(true) end
          return vim.defer_fn(function() when_stopped(tries - 1) end, 200)
        end
      end
      start()
    end
    when_stopped(50)
  end

  -- Half a second after the last of them: a package still counts as being
  -- installed while it says that it is.
  local timer = assert(vim.uv.new_timer())
  registry:on("package:install:success", vim.schedule_wrap(function(pkg)
    if not vim.tbl_contains(names, pkg.name) then return end
    timer:start(500, 0, vim.schedule_wrap(function()
      for _, name in ipairs(names) do
        local found, other = pcall(registry.get_package, name)
        if found and other:is_installing() then return end
      end
      restart()
    end))
  end))
end

--- Note when the server started with `config` has read the project: until
--- then it answers questions about tests and main classes with nothing.
---@param config table
function M.watch(config)
  local servers = require("noethervim.languages.java.project").servers
  local id ---@type integer?
  local on_init = config.on_init
  config.on_init = function(client, ...)
    id = client.id
    servers[id] = { started = vim.uv.now(), ready = false }
    if on_init then return on_init(client, ...) end
  end
  config.handlers = config.handlers or {}
  local theirs = config.handlers["language/status"]
  config.handlers["language/status"] = function(err, result)
    if id and result and result.type == "ServiceReady" then servers[id].ready = true end
    if theirs then return theirs(err, result) end
  end
  -- A server started for a loose file takes its whole directory for source,
  -- and would report on a project inside it, which has a server of its own.
  local publish = config.handlers["textDocument/publishDiagnostics"]
  config.handlers["textDocument/publishDiagnostics"] = function(err, result, ...)
    local owner = result and require("noethervim.languages.java.project").workspace(vim.uri_to_fname(result.uri))
    if owner and config.root_dir and owner ~= vim.fs.normalize(config.root_dir) and #result.diagnostics > 0 then return end
    return (publish or vim.lsp.handlers["textDocument/publishDiagnostics"])(err, result, ...)
  end
  -- A Gradle older than the JDK cannot run on it, and then nothing in the
  -- project resolves: every import is an error, and this is why.
  config.handlers["language/eventNotification"] = config.handlers["language/eventNotification"] or function(_, event)
    local INCOMPATIBLE_GRADLE = 300
    local data = event and event.eventType == INCOMPATIBLE_GRADLE and event.data
    if type(data) ~= "table" then return end
    say(("%s Until then its imports show as errors. Name a newer Gradle in gradle/wrapper/gradle-wrapper.properties "
      .. "(%s), or use a JDK up to %s: https://docs.gradle.org/current/userguide/compatibility.html"):format(
      data.message or "This project's Gradle is too old for this JDK.",
      data.recommendedGradleVersion or "a current one", data.highestJavaVersion or "the one it was made for"))
  end
  -- On its first start the server asks for its plug-ins once more, the
  -- debugger among them, and does without if nobody answers.
  config.handlers["workspace/executeClientCommand"] = config.handlers["workspace/executeClientCommand"]
    or function(_, params)
      if params.command == "_java.reloadBundles.command" then return config.init_options.bundles end
      return nil, { code = vim.lsp.protocol.ErrorCodes.MethodNotFound, message = params.command .. " not supported on client" }
    end
end

--- Read each class of a library once. The debugger opens the class it stops
--- in, and a second stop while jdtls is still answering asked for it again;
--- the second answer then failed on a buffer the first had made read-only.
function M.read_once()
  local jdtls = require("jdtls")
  local open = jdtls.open_classfile
  local reading = {} ---@type table<integer, true>
  jdtls.open_classfile = function(buf, name)
    local function read() return vim.api.nvim_buf_is_valid(buf) and not vim.bo[buf].modifiable end
    if reading[buf] then
      -- Never answered: the next time asks again.
      if not vim.wait(jdtls.settings.jdt_uri_timeout_ms, read) then reading[buf] = nil end
      return
    end
    reading[buf] = true
    local ok, err = pcall(open, buf, name)
    if not ok or read() then reading[buf] = nil end
    if not ok then error(err, 0) end
  end
end

return M
