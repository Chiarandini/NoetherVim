---@type noethervim.LanguageFile
return {
  name = "PHP",
  install = { exe = "php", link = "https://www.php.net/manual/en/install.php" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("php")) .. " {file}" end,
}
