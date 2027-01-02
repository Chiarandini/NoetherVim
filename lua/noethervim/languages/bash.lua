---@type noethervim.LanguageFile
return {
  name = "Bash",
  install = { exe = "bash", link = "https://www.gnu.org/software/bash/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("bash")) .. " {file}" end,
}
