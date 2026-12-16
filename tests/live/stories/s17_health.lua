-- S17: :checkhealth noethervim: the snippets section equals the expected
-- output (tests/live/goldens/health_snippets.txt), over the fixture set in
-- markdown with one choice of yours and one orphaned choice. Paths are
-- normalised; LIVE_RECORD=1 records the file, for review.

local H1 = '{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"header 1","state":"off"}'
local GONE = '{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"No such snippet","state":"off"}'

return function(D)
  -- The expected output is of the fixture set alone: on a copy of your
  -- config, your plugins add collections of their own.
  if D.copy_of then return D.skip("its expected output is the fresh config's") end
  D.make_config({ policy = { GONE, H1 } })
  local h = D.start({ file = D.root .. "/a.md" })
  D.keys(h, "i<Esc>")
  D.settle(h, 1000)
  D.keys(h, ":checkhealth noethervim<CR>")
  D.wait(h, function()
    if D.lua(h, "return vim.bo.filetype") ~= "checkhealth" then return false end
    return table.concat(D.probe(h, "lines"), "\n"):find("Snippets (LuaSnip", 1, true) ~= nil
  end, "the health report", 30000)
  local lines = D.probe(h, "lines")
  D.stop(h)

  local section, inside = {}, false
  for _, l in ipairs(lines) do
    if l:match(" ~$") then inside = l:find("^Snippets %(LuaSnip") ~= nil end
    if inside then section[#section + 1] = l end
  end
  while section[#section] == "" do section[#section] = nil end
  local function norm(l)
    for _, p in ipairs({ vim.uv.fs_realpath(D.root) or D.root, D.root }) do
      l = l:gsub(vim.pesc(p), "<ROOT>")
    end
    -- Which language ids match no filetype depends on Neovim's filetype
    -- list (0.13 knows beancount): the line is checked, not the list.
    return (l:gsub("(match no filetype, so their snippets load nowhere: ).*$", "%1<ids>"))
  end
  section = vim.tbl_map(norm, section)

  local path = D.repo .. "/tests/live/goldens/health_snippets.txt"
  if vim.env.LIVE_RECORD == "1" then
    D.write(path, section)
    io.stdout:write(("recorded %d lines\n%s\n"):format(#section, table.concat(section, "\n")))
    return
  end
  local want = D.read(path)
  D.ok("S17: expected output recorded", want ~= nil, "run with LIVE_RECORD=1")
  if want then D.eq("S17: the snippets section", section, vim.split(want, "\n", { trimempty = true })) end
end
