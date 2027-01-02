--- What <F5> offers in a Java file. nvim-jdtls finds the project's main
--- classes and their class path; the order, the names and the arguments are
--- ours, so that Java reads like the other languages.

local M = {}

local ours = false

--- Call once a Java language server is running, with nvim-dap there.
--- nvim-jdtls may have registered its own by then; it does so once.
function M.setup()
  if ours then return end
  ours = true
  local dap = require("dap")
  require("jdtls").setup_dap({ hotcodereplace = "auto" })
  local adapter, discover = dap.adapters.java, dap.providers.configs.jdtls

  -- Attaching needs no Java of ours, and looking for the test's gives up
  -- without starting the session.
  dap.adapters.java = function(callback, config, ...)
    if config.request ~= "attach" then return adapter(callback, config, ...) end
    return adapter(function(server)
      server.enrich_config = nil
      callback(server)
    end, config, ...)
  end

  dap.providers.configs.jdtls = function(bufnr)
    if vim.bo[bufnr].filetype ~= "java" then return {} end
    local ctx = require("noethervim.run.plan").context(bufnr)
    local this = ctx and require("noethervim.languages.java.project").class_of(ctx.path, ctx.text())
    local entries, others = {}, {}
    for _, config in ipairs(discover(bufnr) or {}) do
      if ctx then
        -- A file in no project is a program by itself.
        local given = ctx.given(require("noethervim.languages.java.project").root(ctx.path) and config.mainClass or ctx.itself)
        if given ~= "" then config.args = given end
        config.cwd = require("noethervim.languages.java.project").cwd(ctx.path)
      end
      if ctx and config.mainClass == this then
        config.name = "This program"
        table.insert(entries, 1, config)
      else
        config.name = "The program " .. config.mainClass
        others[#others + 1] = config
      end
    end
    table.sort(others, function(a, b) return a.name < b.name end)
    vim.list_extend(entries, others)
    if #entries == 0 then
      vim.notify(require("noethervim.util").shown("No class with a main method was found. In a test, press `<Leader>td`."),
        vim.log.levels.WARN, { title = "Debugger" })
    end
    entries[#entries + 1] = { type = "java", request = "attach", name = "A program already running (started with -agentlib:jdwp)", joins = "the program",
      hostName = function() return vim.fn.input("Host: ", "127.0.0.1") end,
      port = function() return tonumber(vim.fn.input("Port: ", "5005")) end }
    return entries
  end
end

return M
