# Rust

## Install

[rustup](https://rustup.rs) installs the compiler, Cargo, rustfmt and
Clippy. The language server is one more component:

```sh
rustup component add rust-analyzer
```

Tests run through [cargo-nextest](https://nexte.st/docs/installation/pre-built-binaries/),
which is a separate program.

## Start a project

```sh
cargo new hello && cd hello
cargo add rand
```

Open `src/main.rs`. A lone `.rs` file compiles and runs without a project,
but it cannot use a crate and has no tests in the editor.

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

`<Leader>rf` runs the target the file belongs to: a program in `src/bin/`,
an example, or the tests of a file in `tests/` or of a library.
`<Leader>rp` is `cargo run`, and asks which when there are several programs.

In a workspace both run from its top directory, so a path you give the
program begins there: `cargo run -p shop -- data/order.json`. From a library
crate, `<Leader>rp` and `<F5>` start one of the workspace's programs, so a
breakpoint in the library is reached. Each program keeps its own
arguments, and `<Leader>ta` runs every crate's tests. A target's
`required-features` are turned on for it.

`<F5>` builds first. It starts the program when the build is good, and
shows the compiler's errors when it is not.

## When something is wrong

- **Nothing is known about the code for the first seconds.** rust-analyzer
  reads the whole project when it starts. The statusline shows when it is
  done, and `:RustLsp` exists from then on.
- **No language server at all.** rustup puts a `rust-analyzer` on your PATH
  that only says the component is missing. Run the command above.

## More commands

<!-- BEGIN GENERATED: rust-commands -->
- `:RustLsp explainError`: explain the error under the cursor
- `:RustLsp expandMacro`: show what a macro expands to
- `:RustLsp runnables`: everything that can run
- `:RustLsp openDocs`: the documentation of what is under the cursor
<!-- END GENERATED: rust-commands -->

## Where to learn

<!-- BEGIN GENERATED: rust-learn -->
- [The Rust book](https://doc.rust-lang.org/book/)
- [Getting started with Cargo](https://doc.rust-lang.org/cargo/getting-started/)
<!-- END GENERATED: rust-learn -->
