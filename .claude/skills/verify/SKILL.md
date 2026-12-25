---
name: verify
description: See a change to Mishka Installer working in a project that uses it, not only in its own suite. Use it after a change to a public function, an option, a DSL, or an error and before saying it works, or when someone asks to run, try, check or show it.
---

# See it work

A green suite says the code does what its tests ask. This says a project can use it.

## 1. Try it as a caller

For one function or a DSL, a script is enough. Run it outside this folder, so only what the package ships is there:

```elixir
Mix.install([{:mishka_installer, path: "<the path of this checkout>"}])

# the example of the docs of what you changed, then the same with a wrong input
```

What else shows it at work:

- The Livebook `guidance/event/hook.livemd`: plugins, order and halting, by hand.
- A script needs a Mnesia folder of its own: set `config :mishka_installer, MishkaInstaller.MnesiaRepo, mnesia_dir: …` to a temporary one
  (`Mix.install/2` takes `config:`), and `MIX_ENV` must not be `test`, where the processes do not start.
- `mix test --only production_release`: an install and a stopped plugin through a restart of a real release.
- `mix test --only distributed`: two nodes.

## 2. Try it wrong

An empty input, a wrong type, an option that does not exist, a dependency that is not there. The error says what to do, in words of
the caller and not of our code.

## 3. Try who already uses it

When what others call has changed: compile one Mishka repo that uses it against this checkout (`docs/STRUCTURE.md` says who), and run its
tests of that part. Leave no local line behind in that repo.

## 4. Show it

The script and what it printed, the wrong inputs and their errors, the repo you compiled against it, and what you did not try.
