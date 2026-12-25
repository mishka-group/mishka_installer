# Which tool for which problem

A log line, a test that goes red and `dbg/1` come first. When they do not show the cause, take one tool from here, for one question.
The versions they were tried with are in the text.

| The problem | Take | In the project |
|---|---|---|
| something is slow, hangs or restarts, and you can make it happen again | insider: [insider.md](insider.md) | nothing |
| which process, how much memory, which calls arrive | recon: [recon.md](recon.md) | nothing: loaded for the session |
| you wrote a process, a supervisor or an ETS table: can it deadlock or race | Argus, below | nothing |

One event's plugins are slow: `MishkaInstaller.Event.Hook.profile/2` times each. A plugin does not run: `Hook.plugin_health/2` and
`Hook.event_health/2` say why. Ask those first.

This library has no page and no server. Its processes run in the node of the project that uses it, so look there: in your own clone of that
project, on your own port and database, never on the owner's.

## Argus: faults in processes, without running them

[argus_beam](https://hexdocs.pm/argus_beam) (MIT, 0.28.0; the package `argus` is something else) reads the compiled code and finds call cycles, races on a name or a
table, wrong supervision and messages nobody handles.

```bash
mix escript.install hex argus_beam
mix compile
argus --project beams --ebin _build/dev/lib/mishka_installer/ebin --state-dir _build/argus --analyses otp,security
```

- The command is written out for a reason: plain `argus` refuses a Mix project, `--all` can crash outside Mix (exit 3), and without
  `--state-dir` it leaves an `.argus/` folder here. The folder for `PATH` is the one of [insider.md](insider.md).
- Exit 0 is a run, with or without findings (`--fail-on error` changes that); 3 means it could not look, not that all is well.
- Run it after work on a process, a supervisor or a table, and before a release. It is no step of `mix ci`: the first run fetches an
  engine of about 150 MB and takes minutes; later ones take seconds when little changed.
- **A finding is a lead.** Read the code it names, and prove it with a test before you fix it. In our own code one was wrong: a timer it
  called unguarded stood behind `connected?/1`.
- **"0 findings" is no proof.** It missed a race we planted, and an old build has nothing to find: compile first, and check that
  the folder holds this project's modules.
- Its store in `~/.cache/argus` grows; `argus gc` empties what is no longer used.
