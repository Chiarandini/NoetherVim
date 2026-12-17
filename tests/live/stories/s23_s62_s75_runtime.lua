-- snipdex's fx-runtime pack (snippets added from code, to tex) in tex.
-- S23: its collection is listed, off by default in tex; its snippets are
-- named, except the two whose name repeats, which read `unnamed`.
-- S62: set to `on` for tex (<A-f>), then <C-x> on one of its uniquely
-- named snippets in tex: persisted as {fx-runtime, name, ft = tex, off}
-- (reach: tex only); the rest of the pack works; survives a restart.
-- S75: in a tex buffer, <C-a> on fx-runtime (reading off): on+auto in
-- tex, and the result names both reaches (the collection for tex, its
-- autosnippets everywhere it is on).

local function at_body(D, h) D.lua(h, "vim.api.nvim_win_set_cursor(0, { 3, 0 })") end
local function tab(D, h, trigger) return D.typed_after(h, "", trigger .. "<Tab>") end

local function rows(D, h)
  return D.lua(h, [==[
    local out = {}
    for _, r in ipairs(require("snipdex").snippets({ ft = "tex" })) do
      if r.collection == "fx-runtime" then
        out[r.triggers[1]] = { name = r.id.name or vim.NIL, unnamed = r.unnamed or vim.NIL, state = r.state }
      end
    end
    return out]==])
end

--- fx-runtime's records (on a copy of your config, the converter adds
--- NoetherVim-tex's).
local function records(D, h)
  local out = {}
  for _, r in ipairs(D.probe(h, "records") or {}) do
    if r.collection == "fx-runtime" then
      out[#out + 1] = table.concat({ r.collection, r.name or "-", r.kind or "-", r.ft or "-", r.state }, " ")
    end
  end
  return out
end

local function s23_s62(D)
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex")
  local h = D.start({ file = tex })
  at_body(D, h)
  D.collections(h)
  local line = D.coll_line(h, "fx-runtime") or ""
  D.ok("S23: fx-runtime is listed, off by default in tex", line:match("^off%s+default·tex") ~= nil, line)
  D.close(h)
  local r = rows(D, h)
  D.eq("S23: runtime one is named", r.fxrt1 and r.fxrt1.name, "runtime one")
  D.ok("S23: the repeated name reads unnamed", r.fxrt2 and r.fxrt2.unnamed ~= vim.NIL and r.fxrt3 and r.fxrt3.unnamed ~= vim.NIL,
    vim.inspect(r))
  D.ok("S23: off, nothing expands", tab(D, h, "fxrt1") ~= "one")

  -- S62.
  D.collections(h)
  D.coll(h, "fx-runtime")
  D.keys(h, "<A-f>")
  D.choose(h, "tex")
  D.choose(h, "on")
  D.close(h)
  D.eq("S62: on for tex: fxrt1 expands", tab(D, h, "fxrt1"), "one")
  D.picker(h)
  D.row(h, "fxrt1", "fx-runtime", "tex")
  D.keys(h, "<C-x>")
  D.close(h)
  local recs = records(D, h)
  D.ok("S62: persisted as {fx-runtime, runtime one, ft = tex, off}", vim.tbl_contains(recs, "fx-runtime runtime one - tex off"),
    vim.inspect(recs))
  D.ok("S62: fxrt1 is off", tab(D, h, "fxrt1") ~= "one")
  D.eq("S62: the rest of the pack works", tab(D, h, "fxrttail"), "tail")
  h = D.restart(h, { file = tex })
  at_body(D, h)
  D.ok("S62: after a restart, still off", tab(D, h, "fxrt1") ~= "one")
  D.eq("S62: and the rest still works", tab(D, h, "fxrttail"), "tail")
  D.stop(h)
end

local function s75(D)
  D.make_config({ tex = true })
  local tex = D.tex_file(D.root .. "/a.tex")
  local h = D.start({ file = tex })
  at_body(D, h)
  D.collections(h)
  D.coll(h, "fx-runtime")
  D.keys(h, "<C-a>")
  D.wait(h, function() return ((D.coll_line(h, "fx-runtime") or ""):match("^(%S+)")) == "on+auto" end, "fx-runtime on+auto")
  D.close(h)
  D.ok("S75: on+auto in tex", true)
  local recs = records(D, h)
  table.sort(recs)
  D.eq("S75: the collection for tex, its autosnippets everywhere", recs,
    { "fx-runtime - - tex on", "fx-runtime - auto - on" })
  local said = vim.tbl_map(function(m) return m.msg end, D.probe(h, "messages_with", "Switched"))
  D.eq("S75: the result names both reaches", #said, 2)
  D.eq("S75: its autosnippet fires in tex", D.typed_after(h, "x ", ";fxrt"), "x auto")
  D.stop(h)
end

return function(D)
  local base = D.root
  D.root = base .. "-s23"
  s23_s62(D)
  D.root = base .. "-s75"
  s75(D)
end
