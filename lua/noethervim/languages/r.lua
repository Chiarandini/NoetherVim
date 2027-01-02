---@type noethervim.LanguageFile
return {
  name = "R",
  install = { exe = "Rscript", link = "https://cran.r-project.org/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("Rscript")) .. " {file}" end,
}
