local function mine(mode, lhs) vim.keymap.set(mode, lhs, "<Nop>", { desc = "MINE" }) end

mine("n", "j")
mine("n", "<leader>s")
mine("n", "]h")
mine({ "n", "x", "o" }, "]i")
mine("x", "<Tab>")
mine("x", "af")
-- Guarded, so that a key which does not exist yet fails one check only.
pcall(vim.keymap.del, "n", "<C-w>u")
vim.g.sentinel_end = true
