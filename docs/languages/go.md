# Go

## Install

[Go](https://go.dev/doc/install), or your package manager's. NoetherVim
installs gopls, goimports and the debugger delve itself.

## Start a project

Go wants a module for anything beyond one file:

```sh
mkdir hello && cd hello
go mod init example.com/hello
go get github.com/fatih/color
```

Open `main.go`. The name can be anything until you publish it;
`example.com/` is reserved for that purpose.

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

## What is recognised

`<Leader>rf` runs the package of the file, so the other files of the program
are compiled with it, and runs the tests where the package is a library.
`<Leader>rp` runs the module's program, or asks which one under `cmd/`.

A program runs from the module's top directory, so a path you give it with
`<Leader>ra` begins there. Go's own flags come before the file names:
`-n 3 data/order.json`. From a library, `<Leader>rp` and `<F5>` start one of
the module's programs, so a breakpoint in the library is reached, and
`<Leader>ta` runs the tests of every package.

`<Leader>ff` formats, and adds and removes imports.

## When something is wrong

- **"Go tests run in a module, and this file is in none".** `go mod init`
  in that directory, as above.
- **`no required module provides package ...`** `go get` it, or run
  `:GoModTidy`, which adds what the code imports.

## More commands

<!-- BEGIN GENERATED: go-commands -->
- `:GoIfErr`: write the `if err != nil`
- `:GoAddTag`: add tags to the fields of a struct
- `:GoImpl`: write the methods an interface asks for
- `:GoAddTest`: write the test of a function
- `:GoModTidy`: go mod tidy
<!-- END GENERATED: go-commands -->

## Where to learn

<!-- BEGIN GENERATED: go-learn -->
- [A Tour of Go](https://go.dev/tour/)
- [How to lay out a module](https://go.dev/doc/modules/layout)
<!-- END GENERATED: go-learn -->
