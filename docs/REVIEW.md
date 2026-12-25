# Reviewing a change to Mishka Installer

For a person or an agent who reviews. The rules a change follows are in [AGENTS.md](../AGENTS.md).

## Important

Report these first, and hold the change for them:

- **A caller breaks with no warning**: a public function, an option, a DSL word, an error or a generated file that changed
  shape and has no line in `CHANGELOG.md`.
- **An input from outside is trusted**: an atom made from it, a path, a template or HTML built from it, a size with no limit.
- **A failure is taken for a yes**: a check that answers `:ok` when it could not run.
- **A secret or personal data is written down**: in a log, an error, telemetry, or the state of a process, which a crash logs whole.
- **It works only in the CMS**: a name of the CMS, a site or an extension in the code; an optional dependency used where it may be missing.
- **A plugin that failed is taken for one that answered**: a caller that asked for `raised:` or `cannot_run:` and gets its own input back.
- **A plugin an operator stopped runs again** by itself: after a restart, a new version, or a dependency that came back.
- **`Hook.call/3` waits**: a message to a process, a read of Mnesia or a lock on the way.
- **A package is loaded unchecked**: a remote install from a host or repo that is not allowed, over another scheme than `https`, past the
  archive limits, outside the extensions directory, or over a protected app.
- **The compiled event and the stored statuses disagree**, on this node or another.

## How

- Each finding names the file and line, the input that breaks it, and what the caller then sees; a rule of
  `AGENTS.md` or of the `mishka-code-design` skill is named by its number or heading.
- A claim you could not confirm is a question.
- Skip: generated files, copied skills in `.claude/skills/`, what `mix ci` checks, `mix.lock` and `dependency-rules.md`.
- At most five remarks on style, after everything else.
- Nothing important found is a good review: say what you checked.
