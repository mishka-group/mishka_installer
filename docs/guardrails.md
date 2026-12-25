# Guardrails

The full gate is `mix ci` (it runs in the test env; the steps are the `ci` alias of `mix.exs`). CI on GitHub (`.github/workflows/ci.yml`, see
`.claude/skills/mishka-ci/`) runs fewer of them through the shared Mishka workflow: the audits, the compile, the format and the tests, the
`distributed` ones too, on two Elixir versions.
Credo, Sobelow, Dialyzer and ExDNA run only in `mix ci`, so run it. No rule a tool holds is repeated in `AGENTS.md`.

One-time per clone: `git config core.hooksPath .githooks`.

| Step | Tool | Catches |
|---|---|---|
| Dangerous git | `.claude/hooks/block-dangerous-git.sh` | push, hard reset, clean, forced branch delete by an agent. It matches text: the rule is what holds |
| Not to be undone | `permissions` in `.claude/settings.json` | a forced push, a lost stash, a Hex release, a read of a `.env` file; a PR merge asks |
| Commit hook | `.githooks/pre-commit` | format and `credo --strict` on staged files |
| Push hook | `.githooks/pre-push` | says how far the branch is behind `master`, and that code changed with no test; it never stops a push |
| Audit | `mix hex.audit`, `mix deps.audit`; in CI also `mix deps.unlock --check-unused` | retired or vulnerable packages, unused locks |
| Audit, daily | `.github/workflows/hex-audit.yml` | an advisory published after the package was locked |
| Compile | `mix compile --warnings-as-errors` | every warning |
| Format | `mix format --check-formatted` | style drift |
| Lint | `mix credo --strict` (with `ex_slop` and `jump_credo_checks`, `.credo.exs`) | bugs, smells, patterns written by habit |
| Security | `mix sobelow --config` (`.sobelow-conf`) | unsafe code and config |
| Types | `mix dialyzer` (exceptions in `.dialyzer_ignore.exs`, each with its reason) | wrong shapes |
| Copies | `mix ex_dna --max-clones 0` | copied code |
| Tests | `mix test`; in CI with `--warnings-as-errors` | behaviour |
| Licenses | `reuse lint` by hand; no workflow runs it | a new file with no SPDX header or entry; the older source files have none yet (`TODO.md`) |

**What the first two rows do not hold.** Both match the text of a command, not what it does: a script, an
alias or `git -C <dir> push --force` passes, and an `Edit`
rule does not see a program that writes the file itself, nor a `Read` rule a `grep -r` or a script that prints it. They stop a slip. What must hold whoever runs
it needs branch protection on GitHub. A command that is refused goes to the owner, never to another
spelling. The settings count only in a session started at the root of this repo.

## Project checks

Rules no general tool knows become tests here. A `FRICTION.md` row seen twice becomes one.

| Check | Where | Catches |
|---|---|---|
| The files for agents are true | `test/mishka_installer/agent_files_test.exs` | a hard rule taken out, renamed or renumbered; a page under `docs/` the index cannot reach, an ADR missing from the list or a heading, a number used twice, a link or path to nothing; `AGENTS.md` over 2,600 words, a page of `docs/principles/` over 600 or without its line |
| The event compiler never drops or doubles a plugin's work | `test/event/` | order, dependencies, a plugin that raises or is not loaded, a plugin whose extension is gone |
| Discovery finds what the code fires | `test/event/discovery_property_test.exs` | a call shape, made by a property test, that the bytecode reader misses |
| Two nodes agree | `mix test --only distributed`, in CI and by hand | a record that does not reach the other node |
| It survives a restart | `mix test --only production_release`, by hand | an install or a stopped plugin lost when a real release is killed and started again |
| The hot path stays fast | `MIX_ENV=test mix run bench/hook_call.exs`, by hand | a slower `Hook.call/3`; it only prints numbers |
