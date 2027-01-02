---@type noethervim.LanguageFile
return {
  name = "sh",
  install = { exe = "sh", link = "https://www.gnu.org/software/bash/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("sh")) .. " {file}" end,
}
