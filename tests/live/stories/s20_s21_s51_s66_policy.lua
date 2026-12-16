-- The policy file when it cannot be used.
-- S20: NOETHERVIM_NO_USER=1 with a policy file holding an off record: that
-- snippet is on; no file written; <C-x> is refused with "your config is
-- off".
-- S21: a policy file with conflict markers: one warning naming the
-- conflict; the last good choices applied; <C-x> refused naming the line;
-- the converter does not run.
-- S51: the collections view deletes an orphaned choice: the record leaves
-- the policy file; the notice does not return.
-- S66: config directory read-only, <C-x> pressed twice: both presses are
-- answered with the refusal.

local H1 = '{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"header 1","state":"off"}'
local H2 = '{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"header 2","state":"off"}'
local GONE = '{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"No such snippet","state":"off"}'

--- Every file under a directory, with its size, sorted.
local function tree(dir)
  local out = {}
  for name, kind in vim.fs.dir(dir, { depth = 10 }) do
    if kind == "file" then out[#out + 1] = name .. ":" .. (vim.uv.fs_stat(dir .. "/" .. name) or {}).size end
  end
  table.sort(out)
  return out
end

local function switch_off(D, h, label)
  D.picker(h)
  D.row(h, label, "friendly-snippets", "markdown")
  D.keys(h, "<C-x>")
  D.settle(h, 300)
end

local function s20(D)
  -- NOETHERVIM_NO_USER turns your config off, so a copy of it would run
  -- as the fresh config does, minus the plugins only your specs install.
  if D.copy_of then return D.ok("S20: runs on the fresh config (NO_USER turns yours off)", true) end
  D.make_config({ specs_outside_user = true, policy = { H1 } })
  local before_policy, before_tree = D.read(D.policy_path()), tree(D.config())
  local h = D.start({ file = D.root .. "/a.md", env = { NOETHERVIM_NO_USER = "1" } })
  D.eq("S20: h1 is on", D.expand(h, "h1"), "# ")
  switch_off(D, h, "h1")
  local said = D.probe(h, "messages_with", "nothing switched")
  D.ok("S20: <C-x> is refused: your config is off", #said == 1 and said[1].msg:find("your config is off", 1, true), vim.inspect(said))
  D.close(h)
  D.eq("S20: still on", D.expand(h, "h1"), "# ")
  D.stop(h)
  D.eq("S20: the policy file is untouched", D.read(D.policy_path()), before_policy)
  D.eq("S20: no file written in the config", tree(D.config()), before_tree)
end

local function s21(D)
  D.make_config({})
  local h = D.start({ file = D.root .. "/a.md" })
  switch_off(D, h, "h1")
  D.close(h)
  D.stop(h)
  -- A merge left both sides in; and an old option the converter would take.
  local text = D.read(D.policy_path())
  local conflicted = text:gsub(vim.pesc(H1), "<<<<<<< HEAD\n" .. H1 .. "\n=======\n" .. H2 .. "\n>>>>>>> laptop")
  D.write(D.policy_path(), conflicted)
  conflicted = D.read(D.policy_path())
  D.set_user_config(table.concat({
    "return { snippets_disabled = {",
    '  { ft = "markdown", owner = "friendly-snippets", file = "snippets/markdown.json", trigger = "h3" },',
    "} }" }, "\n"))
  local marker_line
  for i, l in ipairs(vim.split(conflicted, "\n")) do if l:match("^<<<<<<<") then marker_line = i break end end

  h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  local damaged = D.notice(h, "damaged")
  D.settle(h, 1000)
  damaged = D.probe(h, "kinds", "damaged")
  D.eq("S21: one warning", #damaged, 1)
  D.eq("S21: it names the conflict and its line", { damaged[1].conflict, damaged[1].line }, { true, marker_line })
  local said = D.probe(h, "messages_with", "merge-conflict markers")
  D.eq("S21: shown once", #said, 1)
  D.ok("S21: last good choices: h1 still off", not D.expand(h, "h1"):match("^#"))
  D.eq("S21: h2 (only on the other side) is on", D.expand(h, "h2"), "## ")
  switch_off(D, h, "h2")
  said = D.probe(h, "messages_with", "nothing switched")
  D.ok("S21: <C-x> refused, naming the line", #said == 1 and said[1].msg:find("damaged", 1, true)
    and said[1].msg:find(("(line %d)"):format(marker_line), 1, true), vim.inspect(said))
  D.close(h)
  D.eq("S21: the converter did not run", #D.probe(h, "kinds", "converted"), 0)
  D.eq("S21: h3 is untouched (not converted)", D.expand(h, "h3"), "### ")
  D.stop(h)
  D.eq("S21: the file is as the merge left it", D.read(D.policy_path()), conflicted)
end

local function s51(D)
  D.make_config({ policy = { GONE } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  local n = D.notice(h, "orphaned")
  D.ok("S51: the orphaned choice is named", n[1].records and #n[1].items == 1, vim.inspect(n))
  local said = D.probe(h, "messages_with", "no longer there")
  D.ok("S51: the message names it and the way to delete it", #said == 1 and said[1].msg:find("No such snippet", 1, true)
    and said[1].msg:find("<A-d>", 1, true), vim.inspect(said))
  D.collections(h)
  D.coll(h, "No such snippet", true)
  D.ok("S51: the row reads orphaned", (D.probe(h, "picker_current_line") or ""):match("^orphaned") ~= nil,
    D.probe(h, "picker_current_line"))
  D.keys(h, "<A-d>")
  D.wait(h, function() return #(D.probe(h, "records") or { 1 }) == 0 end, "the record to leave the file")
  D.ok("S51: the record leaves the policy file", true)
  D.ok("S51: and the view", not table.concat(D.probe(h, "picker_lines"), "\n"):find("orphaned", 1, true))
  D.close(h)
  h = D.restart(h, { file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  D.settle(h, 1500)
  D.eq("S51: the notice does not return", #D.probe(h, "kinds", "orphaned"), 0)
  D.stop(h)
end

local function s66(D)
  D.make_config({})
  vim.uv.fs_chmod(D.config(), tonumber("555", 8))
  local ok, err = pcall(function()
    local h = D.start({ file = D.root .. "/a.md" })
    switch_off(D, h, "h1")
    D.keys(h, "<C-x>")
    D.settle(h, 300)
    local said = D.probe(h, "messages_with", "nothing switched")
    D.eq("S66: both presses answered", #said, 2)
    D.ok("S66: with the refusal", said[2] and said[2].msg:find("read-only", 1, true), vim.inspect(said))
    D.close(h)
    D.eq("S66: h1 still on", D.expand(h, "h1"), "# ")
    D.stop(h)
  end)
  vim.uv.fs_chmod(D.config(), tonumber("755", 8))
  if not ok then error(err, 0) end
  D.eq("S66: no policy file", D.read(D.policy_path()), nil)
end

return function(D)
  local base = D.root
  for _, s in ipairs({ { "s20", s20 }, { "s21", s21 }, { "s51", s51 }, { "s66", s66 } }) do
    D.root = base .. "-" .. s[1]
    s[2](D)
  end
end
