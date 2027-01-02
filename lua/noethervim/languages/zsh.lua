---@type noethervim.LanguageFile
return {
  name = "Zsh",
  install = { exe = "zsh", link = "https://www.zsh.org/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("zsh")) .. " {file}" end,
}
