--- The Java that jdtls runs on, and what jdtls needs of it.

local M = {}

--- jdtls 1.63 bundles an Eclipse JDT compiled for Java 25, while its
--- launcher still only checks for 21: on 21 it starts and never comes up.
M.MIN = 25

--- The major version in what `java -version` prints.
---@param out string
---@return integer?
local function parse(out)
  local v = tonumber(out:match('version "(%d+)'))
  -- "1.8.0_x" is Java 8.
  if v == 1 then v = tonumber(out:match('version "1%.(%d+)')) end
  return v
end

--- Ask for the major version of the Java jdtls's launcher picks ($JAVA_HOME's,
--- else the one on PATH); nil when there is none or it cannot be read. Java
--- takes a third of a second to say, so nothing waits for it.
---@param done fun(major: integer?)
function M.major(done)
  local java = vim.env.JAVA_HOME and vim.fs.joinpath(vim.env.JAVA_HOME, "bin", "java") or "java"
  if vim.fn.executable(java) ~= 1 then return done(nil) end
  local ok = pcall(vim.system, { java, "-version" }, { text = true }, vim.schedule_wrap(function(r)
    -- It prints to stderr.
    done(parse((r.stderr or "") .. (r.stdout or "")))
  end))
  if not ok then done(nil) end
end

--- Where to get a current JDK, and how jdtls finds it.
M.REMEDY = "install a JDK " .. M.MIN .. " or newer (https://adoptium.net/) and put it first on PATH, or point JAVA_HOME at it"

return M
