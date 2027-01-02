--- The Java that jdtls runs on, and what jdtls needs of it.

local java = require("noethervim.languages.java.project")

local M = {}

M.MIN = java.JDK

--- Ask for the major version of the Java jdtls's launcher picks ($JAVA_HOME's,
--- else the one on PATH); nil when there is none or it cannot be read. Java
--- takes a third of a second to say, so nothing waits for it.
---@param done fun(major: integer?)
function M.major(done)
  if vim.fn.executable(java.exe()) ~= 1 then return done(nil) end
  local ok = pcall(vim.system, { java.exe(), "-version" }, { text = true }, vim.schedule_wrap(function(r)
    -- It prints to stderr.
    done(java.major((r.stderr or "") .. (r.stdout or "")))
  end))
  if not ok then done(nil) end
end

--- Where to get a current JDK, and how jdtls finds it.
M.REMEDY = "install a JDK " .. M.MIN .. " or newer (https://adoptium.net/) and put it first on PATH, or point JAVA_HOME at it"

return M
