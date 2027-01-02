# A language of your own

*Experimental: the fields may change before 1.0, and NEWS.md will say so.*

For a language that has no bundle you can write what the keys do: run a file
or a project, run its tests, debug it. `:NoetherVim language` then works for
it as for the others. One file describes it, named after the filetype:
`lua/languages/zig.lua` for Zig. Run `:set filetype?` in a file to see the
name.

`:NoetherVim templates` has a complete one for Zig. A short one:

```lua
-- ~/.config/nvim/lua/languages/gleam.lua
return {
  name = "Gleam",
  install = { exe = "gleam", link = "https://gleam.run/getting-started/installing/" },
  root = { "gleam.toml" },
  project = "gleam run -- {args}",
  tests = "gleam test",
}
```

## The fields

| Field | |
|---|---|
| `name` | what it is called |
| `install` | `exe`, its main program; `link`, the page that says how to get it; `version`, the command that prints its version, if that is not `<exe> --version` |
| `root` | the files at the top of a project, or a function from a path to the directory. They are looked for from the file upward, as far as the top of the repository |
| `start` | the command that makes the current directory a project |
| `file` | what `<Leader>rf` runs. Without one, or when it gives nothing, what `project` runs. Lua, Ruby, Julia, Perl, PHP, R and shell files keep their interpreter |
| `project` | what `<Leader>rp` runs; it needs `root` |
| `tests` | what `<Leader>ta` runs, all the tests at once |
| `errors` | the `'errorformat'` of what a failed run prints, so that `:cc` and `]q` go there |
| `debugger` | `"codelldb"`, for a language compiled to native programs |
| `learn` | pages to read, as `{ title, link }` |

`name` and `install` have to be there. What you leave out is not offered.

`file`, `project` and `tests` are a command, a table, or a function that
returns one of the two. The function is given `path`, `dir`, `root` (the
project, or nil) and `text()` (what is in the file). In a command, `{file}`,
`{dir}` and `{args}` are filled in, and `{program}` in one that builds. The
arguments you set with `<Leader>ra` go to the end of a command without
`{args}`; `tests` gets none.

A table says more than a command can:

- `build`: the command that only builds. `<F5>` needs it, and builds before
  every start.
- `program`: what it builds, from `cwd`. For a file it is a
  place in the cache by default.
- `cmd`: what runs. By default `build`, and then the program.
- `cwd`: where; the project, or the directory of the file, by default. A
  relative one begins there.
- `note`: something to say beside it.

## The language server, the formatter, the highlighting

These are plugins that NoetherVim has already, so they are set up in
`lua/plugins/`:

```lua
-- ~/.config/nvim/lua/plugins/zig.lua
return {
  { "neovim/nvim-lspconfig", opts = { servers = { "zls" }, ensure_installed = { "zls" } } },
  { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "zig" } } },
  { "stevearc/conform.nvim", opts = { formatters_by_ft = { zig = { "zigfmt" } } } },
}
```

To run one test at a time, add the language's neotest adapter as the header of
the test bundle shows, and leave `tests` out.

## When something is wrong

- **Nothing changed.** A language is read once: restart Neovim.
- **"is not used".** The message names the field. `:checkhealth noethervim`
  has it too.
- **The language is one of NoetherVim's.** Then the file is not read. Change
  its commands with `run` in `lua/config.lua`
  ([how](README.md#a-command-of-your-own)).
