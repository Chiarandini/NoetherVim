-- Your lua/{options,keymaps,autocmds,highlights}.lua, once every start
-- plugin has been configured. See lua/noethervim/user_layer.lua.
require("noethervim.user_layer").run()
-- What your files left free of the keys whose bundle is off.
vim.cmd.source(vim.fn.fnameescape(
  vim.api.nvim_get_runtime_file("lua/noethervim/keymaps/standins.lua", false)[1]))
