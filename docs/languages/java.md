# Java

## Install

A JDK, 25 or newer, for example [Temurin](https://adoptium.net/installation/).
The language server needs that version to run on; your project can still
target an older one. Then [Maven](https://maven.apache.org/install.html) or
[Gradle](https://gradle.org/install/) for projects. NoetherVim installs the
language server (jdtls), the debugger and the test runner itself.

## Start a project

A single file with a `main` method runs as it is. Tests and libraries need
Maven or Gradle:

```sh
mvn archetype:generate -DgroupId=com.example -DartifactId=hello \
  -DarchetypeArtifactId=maven-archetype-quickstart -DarchetypeVersion=1.5 \
  -DinteractiveMode=false
```

```sh
mkdir hello && cd hello
gradle init --type java-application --package com.example --use-defaults
```

Open `App.java`: under `src/main/java/` with Maven, and under
`app/src/main/java/` with Gradle.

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

Maven and Gradle, through the project's `mvnw` or `gradlew` when it has one.
`<Leader>rf` runs the class you are in and `<Leader>rp` the project's. Tests
are JUnit 5's; the first one offers to fetch JUnit's own runner.

In a Maven build of several modules programs run from its top directory, so a
path you give with `<Leader>ra` begins there. From a library module,
`<Leader>rp` and `<F5>` start a program of another module, and `<Leader>ta`
runs the tests of every module. Gradle runs a program in its module's own
directory.

## When something is wrong

- **Everything is slow at first.** The server reads the whole project and
  its libraries the first time, which can take a minute. The statusline
  shows when it is done.
- **Every import is an error in a Gradle project.** Each JDK needs a Gradle
  that knows it. NoetherVim says so, with the version to put in
  `gradle/wrapper/gradle-wrapper.properties`.
- **The server does not know a library you just added.** `:JdtUpdateConfig`
  reads the build file again.
- **A `bin/` directory appeared.** In a Gradle project the server compiles
  there. Add it to `.gitignore`.

## More commands

<!-- BEGIN GENERATED: java-commands -->
- `:JdtCompile`: compile, and list the errors
- `:JdtUpdateConfig`: read the build file again
- `:JdtJshell`: a shell with the project's classes
<!-- END GENERATED: java-commands -->

## Where to learn

<!-- BEGIN GENERATED: java-learn -->
- [Learn Java](https://dev.java/learn/)
- [Getting started with Maven](https://maven.apache.org/guides/getting-started/)
<!-- END GENERATED: java-learn -->
