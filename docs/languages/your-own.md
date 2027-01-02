# A language of your own

*Experimental: the fields may change before 1.0, and NEWS.md will say so.*

You can write what the keys do in a language: run a file or a project, run its
tests, debug it. This page begins with a language that has no bundle.
[Changing one of NoetherVim's](#changing-one-of-noethervims) is the same file
with less in it.

In a file of a language NoetherVim does not know, `:NoetherVim language` begins
one for you, and from then on works as it does for the others. One file describes it, named after the filetype:
`lua/languages/zig.lua` for Zig. Run `:set filetype?` in a file to see the
name.

`<Leader>rf` and `<Leader>rp` come with the `task-runner` bundle, `<Leader>ta`
with `test` and `<F5>` with `debug`. Turn them on in `init.lua`.

`:NoetherVim templates` has a complete one for Zig, and one for its language
server and formatter. A short one:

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
project, or nil), `text()` (what is in the file) and `tool(name)` (the program
of that name that mise, asdf, pyenv and the like use here). In a command, `{file}`,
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

## Changing one of NoetherVim's

A file named after one of NoetherVim's languages is laid over NoetherVim's
own, so write only what you change:

```lua
-- ~/.config/nvim/lua/languages/python.lua
return {
  file = function(ctx)
    if ctx.root then return nil end
    return "python3 -X dev {file}"
  end,
}
```

- A field of yours replaces NoetherVim's. So does a table, whole: `learn` with
  one page in it is that one page.
- A function that returns nil leaves it to NoetherVim. Here, a file in a
  project runs as it did: with the project's environment, which a `python3` of
  yours knows nothing of.
- `<F5>` builds what your command says with `build`. Without one it starts
  what NoetherVim would. In JavaScript it follows your `project` command.
- NoetherVim's commands know NoetherVim's project files. With a `root` of
  yours, say what `project` runs as well.
- With `tests` of yours, `<Leader>ta` runs them, and `<Leader>tt` still runs
  the one under the cursor.

TypeScript, JSX and HTML use `javascript`, and C++ uses `c`. A file of yours
changes only the filetype it is named after. To change a second one in the
same way, let its file name the first:

```lua
-- ~/.config/nvim/lua/languages/typescript.lua
return "javascript"
```

NoetherVim's own are in
[lua/noethervim/languages](../../lua/noethervim/languages), in the same format.
They are good to read, and not to copy: a copy no longer gets the fixes.

For a command in one project only, use `run` in `lua/config.lua`
([how](README.md#a-command-of-your-own)).

## The fields that may change

NoetherVim's own files use some fields more, for what one language needs:
`toolchain`, `place`, `ready`, `test_file`, `code_file` and others. A function
is given more as well: `await`, `given`, `itself`. They are described with their
types in
[lua/noethervim/language/init.lua](../../lua/noethervim/language/init.lua), at
`noethervim.LanguageFile`. You can use them, but they may change in any
release.

## The language server, the formatter, the highlighting

These are plugins that NoetherVim has already, so they are set up in
`lua/plugins/`, as for any other plugin. In a file of your language, run
`:NoetherVim language` and press `<CR>` on "Set one up": it begins the file,
with the names it knows. (The card needs `lua/languages/<filetype>.lua`; `name`
and `install` are enough.) For Zig:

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

- **Nothing changed.** The file is read again when you save it. Look at its
  name: it has to be the filetype, as `:set filetype?` gives it.
- **"is not used".** The message names the field. `:checkhealth noethervim`
  has it too.
