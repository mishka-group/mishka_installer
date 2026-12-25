# Working here: clones, tests, who uses this, gaps

## Tests on their own

`mix deps.get`, then `mix test`, with no `MIX_ENV` exported: the library reads it to choose its tables and paths. A fresh clone needs no
database and no service; each test starts Mnesia in a temporary folder. Two groups are left out of `mix test`:

- `mix test --only distributed` starts a second node. It needs `epmd -daemon`, and CI runs it.
- `mix test --only production_release` builds a real release and restarts it; it takes minutes, and only a person or an agent runs it.

A test run may leave `deployment/` or `MnesiaCore.*` here; both are in `.gitignore`.

## Which repo a fix goes to

Put each fix in the repo that owns the behaviour (the table of `AGENTS.md`). Nothing is pushed to `master` directly:
`.claude/hooks/block-dangerous-git.sh` refuses `git push` from an agent's shell: leave the branch
committed and say so, and the owner (or a session the owner allows) pushes it and opens the PR.
When a fix needs another package's new release, that package is released first.

## Skills

`.claude/skills/` holds Mishka's skills (code design, CI, release, localize, verify), the Elixir skill and Matt
Pocock's engineering skills (MIT).

`elixir-otp-anti-pattern-audit` is this repo's own: an audit of its processes and hot paths, with the findings of 2026-06. Read it before you
touch either, and add what you find.

`test/integration/production_release/mishka_prod_test/` is an app of its own, with its own `mix.exs` and `mix.lock`.

## Who uses it

`docs/STRUCTURE.md` shows who depends on this library. Before you change what others call, search the callers in the sibling
checkouts (`../<name>`) or on GitHub. A caller with a sibling checkout compiles it, one without it takes the Hex release: say which
one you tried.

## Working in parallel

The owner's checkouts are read only. Each agent works in its own clone or worktree. A task is done when everything it made is
committed on its PR branch. A worktree is removed only after its commits are proven to be there
(`git branch --contains <commit>`, `git status` clean, no stash), so no code is lost.

**One branch per repo.** Before a task ends, check every worktree and temporary branch: each commit is on the repo's one PR branch.

## Learn from the existing code

Hard rule 3 in detail. Before writing a new piece, find the same shape already built and follow it:

| For | Read |
|---|---|
| a Spark DSL with its formatter entry, cheat sheets and docs | `guarded_struct/lib/guarded_struct/dsl/`, `mishka_gervaz/lib/mishka_gervaz/dsl/` |
| events, hooks, a registry kept on every node | here: `lib/event/` |
| a provider behind a contract, stand-ins for it, a test kit shipped in `lib/` | `mishka_pay/lib/mishka_pay/` (`test.ex`, `provider_case.ex`, `__test/`) |
| Igniter tasks and their tests | `mishka_chelekom/lib/mix/tasks/` |
| an optional dependency, compiled only when the project has it | `mishka_slug/lib/mishka_slug/` (`ash.ex`, `change.ex`) |

## Known gaps

A gap is a limit, a missing piece or a TODO written anywhere. The commit that writes one adds its line to `TODO.md`, with the
GitHub issue's link; search the issues first. The PR that fixes it removes the line and updates every place that names it.
