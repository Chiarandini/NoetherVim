--- Runs the live stories (tests/live/stories/*.lua), each with a fresh
--- config and state; plugins are installed once.
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
package.path = repo .. "/tests/live/?.lua;" .. package.path
local D = require("driver")
local base = D.root

local wanted = {}
for _, a in ipairs(_G.arg or {}) do wanted[a] = true end
local files = vim.fn.glob(repo .. "/tests/live/stories/*.lua", false, true)
table.sort(files)

-- Install once, into the shared data directory.
D.root = base .. "/install"
-- Everything any story uses: the latex bundle too, with your NoetherVim-tex
-- checkout in place of the published one.
D.make_config({ bundles = { "languages.latex" }, extra_specs = {
  ('{ "Chiarandini/NoetherVim-tex", dir = %q }'):format(D.tex) } })
io.stdout:write("installing plugins (first run only) ...\n")
D.install()

for _, f in ipairs(files) do
  local name = vim.fn.fnamemodify(f, ":t:r")
  if not next(wanted) or wanted[name] or wanted[name:match("^(s%d+)")] then
    D.story = name
    D.root = base .. "/" .. name
    local okf, story = pcall(dofile, f)
    if not okf then
      local msg = story
      story = function() error(msg, 0) end
    end
    local before = D.fail
    D.skipped = nil
    D.last = nil
    local ok, err = xpcall(story, debug.traceback, D)
    if not ok then
      local screen = D.last and select(2, pcall(D.screen, D.last)) or ""
      D.ok("ran to the end", false, tostring(err) .. "\n-- screen of the last Neovim started:\n" .. tostring(screen))
    end
    D.kill_server()
    local verdict = D.fail ~= before and "FAILED" or D.skipped and ("skipped: " .. D.skipped) or "ok"
    io.stdout:write(("%-40s %s\n"):format(name, verdict))
  end
end
if D.notes.ui2_write then
  io.stdout:write(("note: :write met neovim/neovim#41417 (ui2) %d time(s), and wrote when typed again\n"):format(D.notes.ui2_write))
end
io.stdout:write(("%d passed, %d failed\n"):format(D.pass, D.fail))
os.exit(D.fail > 0 and 1 or 0)
