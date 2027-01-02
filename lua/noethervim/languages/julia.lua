---@type noethervim.LanguageFile
return {
  name = "Julia",
  install = { exe = "julia", link = "https://julialang.org/install/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("julia")) .. " {file}" end,
}
