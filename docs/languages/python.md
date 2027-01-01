# Python

## Install

Python 3, from [python.org](https://www.python.org/downloads/) or your
package manager. [uv](https://docs.astral.sh/uv/getting-started/installation/)
is worth installing with it: it makes projects and environments, and
fetches Python itself when a project wants another version. NoetherVim
suggests uv when it is there, and `venv` with `pip` when it is not.

## Start a project

A single file needs no project until it needs a package. Then:

| With uv | Without |
|---|---|
| `uv init hello` and `cd hello` | `mkdir hello` and `cd hello` |
| `uv add requests` | `python3 -m venv .venv` |
| `uv add --dev pytest` | `.venv/bin/python -m pip install requests pytest` |

Open `main.py` in that directory. In a directory that already has your file,
`uv init` alone makes it a project.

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

Running, tests, the debugger and the language server use one Python. The
first of these that exists:

1. the one you picked with `:VenvSelect`, remembered per project
2. `.venv` or `venv` beside the file or above it, and pixi's
3. the environment active in the shell you started Neovim from, conda too
4. what poetry or pipenv say is the project's
5. the version mise, asdf or pyenv names, then `python3`

So a uv, poetry, pipenv or plain `venv` project needs no setting. In a uv
project without `.venv`, `<Leader>rf` goes through `uv run`, which makes it.
A script with its dependencies written at the top (`# /// script`) runs
through uv too. `<Leader>rp` runs `[project.scripts]`, a package's
`__main__.py`, or `main.py`.

In a Django project `<Leader>rp` is `manage.py runserver`, and `<F5>` offers
it as "The project". Tests run with pytest where the project uses it, and
otherwise with unittest or Django's own runner, which need nothing installed.

A conda project is one with an `environment.yml`. The environment it names is
found without activating it.

Notebooks (`.ipynb`) are not in the beta.

A file of a package that is installed in the environment, as uv does with the
project's own, runs as a module from the project's top directory. One that
only defines the `main()` of a script runs that script, and a test file runs
its tests. In a uv workspace everything starts from the workspace's top, a
library's `<Leader>rp` and "The project" under `<F5>` offer the scripts of the
other packages, and `<Leader>ta` runs every package's tests.

Ruff formats and lints. A project that configures black is formatted with
black.

## When something is wrong

- **An import is underlined, or the run says `ModuleNotFoundError`.** The
  package is not in the environment in use. The statusline shows which one
  that is; `no venv` there means none was found. Click it, or run
  `:VenvSelect`.
- **Tests: "pytest is not installed in .venv".** Each environment needs its
  own: the message has the command.
- **The Python of `.venv` is gone.** It was upgraded or removed. Delete
  `.venv` and make it again.

## More commands

<!-- BEGIN GENERATED: python-commands -->
- `:VenvSelect`: use another environment
<!-- END GENERATED: python-commands -->

## Where to learn

<!-- BEGIN GENERATED: python-learn -->
- [The Python tutorial](https://docs.python.org/3/tutorial/)
- [Projects and packages with uv](https://docs.astral.sh/uv/guides/projects/)
- [Testing with pytest](https://docs.pytest.org/en/stable/getting-started.html)
<!-- END GENERATED: python-learn -->
