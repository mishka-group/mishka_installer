# Generators, macros and DSLs

Hard rules 12, 15 and 16 in detail: which Igniter task makes what, and what a macro or a DSL needs. Read it before you
add a dependency, a mix task, a macro or a DSL.

- `mix.exs` and `mix.lock` are committed together.
- Before Igniter code, read how Mishka Chelekom does it
  (<https://github.com/mishka-group/mishka_chelekom>, its mix tasks).
- A Mishka package in `mix.exs` is a plain Hex requirement. A `path:` to a sibling checkout is for your own trial and is never committed.

## The rules

Hard rules 12, 15 and 16 in full.

- **Generate with Igniter, never by hand or with plain mix**: every project, dependency and install step comes from an Igniter task, never `mix new`, `mix phx.new` alone or a hand
  edit of `mix.exs`. **Every mix command we ship is an `Igniter.Mix.Task`** (owner, 2026-12-21), never a bare
  `Mix.Task`; only a check that writes no file, such as a Credo or CI task, may be one, and it says why. Edit
  what the task wrote. The task also does the wiring a hand edit forgets.
- **Spark DSLs are kept current before every commit.** A change to a DSL of ours is committed with its formatter
  entry, cheat sheet and doc links (the commands are below), and `mix ci` checks them. The
  commit that adds the first DSL adds those steps to `mix ci`.
- **Every macro is a Spark DSL, an Ash extension when it can be** (owner, 2026-12-21: in every place that
  needs one): a DSL, a `use` that writes code
  or any `defmacro` that declares something is built with Spark (`Spark.Dsl`,
  `Spark.Dsl.Extension`: sections, entities, transformers, verifiers, an `Info` module), never
  hand-written macros. When it configures a resource or a domain, make it an Ash extension
  (`extensions: [...]`), as `GuardedStruct.AshResource` and `MishkaGervaz.Resource` are. Plain
  `defmacro` stays only where Spark has no place (an `ExUnit.CaseTemplate`, a one-line guard).
  Then rule 15 applies.

## Which task

- a project: `mix igniter.new <name>` (Phoenix: `mix igniter.new <name> --with phx.new`);
- a dependency: `mix igniter.install <package>` (it runs the package's own installer);
- a new mix task of our own: `mix igniter.gen.task`.

Igniter is no dependency here: the first two come from its archive, `mix archive.install hex igniter_new`; the third needs the package itself, added with
the first task we ship. Run with `--dry-run` first when the change
is large.

## Before writing Igniter code

**Before writing any Igniter code** (our own task, an installer, a generator), read how
Mishka Chelekom does it: its mix tasks are the best source to learn Igniter from
(`mishka_chelekom/lib/mix/tasks/`: `mishka_chelekom.install.ex`, `mishka.ui.gen.component.ex`,
`mishka.ui.add.ex`, `mishka.assets.install.ex`, and the rest; repo
https://github.com/mishka-group/mishka_chelekom), with its docs (`README.md`, `usage-rules.md`,
https://hexdocs.pm/mishka_chelekom) and the Igniter docs (https://igniter.hexdocs.pm/readme.html).

## A macro

Every macro that declares something is a Spark DSL, an Ash extension when it can be (rule 16). The one
macro here is `use MishkaInstaller.Event.Hook`, written before the rule. Keep it thin: it holds the options and hands each call to a function
of `Hook`, so a fix reaches a plugin with no compile of it.

## When this repo defines a DSL of its own

Run `mix spark.formatter
--extensions <list>` (the `locals_without_parens` in `.formatter.exs`), `mix spark.cheat_sheets
--extensions <list>` and `mix spark.replace_doc_links`, then `mix format`, and commit what they
change; `mix ci` then runs them with `--check`. Pin the extension list once in `mix.exs` as aliases, as
`guarded_struct/mix.exs` does.

## Usage rules of a library

Before using a library, read its rules in `deps/<package>/usage-rules.md` when it ships them. `dependency-rules.md` is the page that will
link them all, written by `mix usage_rules.sync --yes`; it has none yet (`TODO.md`). Never write those links by hand, and never
in `AGENTS.md`, which every session loads.
