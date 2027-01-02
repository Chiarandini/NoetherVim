---@type noethervim.LanguageFile
return {
  name = "Ruby",
  install = { exe = "ruby", link = "https://www.ruby-lang.org/en/documentation/installation/" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("ruby")) .. " {file}" end,
}
