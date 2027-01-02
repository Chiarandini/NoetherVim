---@type noethervim.LanguageFile
return {
  name = "Perl",
  install = { exe = "perl", link = "https://www.perl.org/get.html" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("perl")) .. " {file}" end,
}
