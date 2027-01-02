# Programming languages

How to run, test and debug code in NoetherVim, and how each language's own
tools fit in. The pages assume you know a little of the language, or are
learning it from the links at their end; NoetherVim does not teach it.

- [Python](python.md)
- [Rust](rust.md)
- [Go](go.md)
- [C and C++](c-cpp.md)
- [Java](java.md)
- [JavaScript, TypeScript and the web](web.md)
- LaTeX has [pages of its own](../onboarding/mathematicians.md).
- [A language of your own](your-own.md), for one that is not here (experimental)

## Turning a language on

Open a file of it. The first time, a window offers the language's bundle
together with the three that run, test and debug code in any language.
`<CR>` shows the change to your `init.lua`; accept it, quit, and start
Neovim again. The first start installs the language server and the other
tools, which takes a minute.

Later, or if you closed the window, `:NoetherVim language` offers the same,
and there you can also turn the bundles on one by one.

## What is missing?

`:NoetherVim language`, or `SearchLeader+cl` (`<Space>cl`), answers that for
the file you are in. It goes through the compiler or interpreter, the
project, the language server, the formatter, running, tests and debugging,
each with its keys below it. `✓` is ready. `✗` is missing, and `<CR>` on that
line does something about it: it opens the official page, or a terminal with
the command typed for you to read and run. `○` is a bundle that is off, and
`<CR>` turns it on.

NoetherVim does not install compilers and does not create project files. It
names the language's own command for that. Where a file has no tests it can
begin them for you, in a buffer that you save or drop.

## The keys

<!-- BEGIN GENERATED: language-keys -->
| Key | |
|---|---|
| `<Leader>rf` | run the file |
| `<Leader>rp` | run the project |
| `<Leader>ra` | set the arguments the program is given |
| `<Leader>ff` | format |
| `<Leader>tt` | run the test under the cursor; `<Leader>to` shows its output |
| `<Leader>ta` | run every test |
| `<Leader>tg` | go to the tests of this file, and back |
| `SearchLeader+t` | find a test |
| `<Leader>td` | debug the test under the cursor |
| `<Leader>db` | breakpoint on or off |
| `<F5>` | start the debugger, and continue |
| `<F10>`, `<F11>` | step over, step into |
<!-- END GENERATED: language-keys -->

`<Leader>` is `\` unless you changed it. All of them, with what each
language runs, are in `:help noethervim-running`,
`:help noethervim-test-adapters` and `:help noethervim-debug`.

`<F5>` starts the debugger. The first time it lists the ways to start; the
first is the program `<Leader>rf` runs. After that it starts the same one
until you quit Neovim, and `<Leader>dD` shows the list again. Set a
breakpoint before, or the program runs to its end. On a Mac laptop hold `fn` for the function keys, or use
`<Leader>dd`, `<Leader>dn` and `<Leader>ds`.

## A command of your own

For one project, name its directory in `lua/config.lua`:

```lua
run = {
  project = { ["~/code/site"] = "make serve" },
},
```

For every project of a language, write what you change in a file named after
the filetype:

```lua
-- ~/.config/nvim/lua/languages/python.lua
return {
  file = "python3 -X dev {file}",
}
```

[A language of your own](your-own.md) has all that can go in it.
