# Changelog for MishkaInstaller 0.1.20

### Fixed:

- In a cluster, an event with a plugin registered with `ephemeral: true` still runs on a node that does not hold the plugin's module: that node leaves the plugin out of the chain and runs the others. Before, one such plugin made every `Hook.call/3` on that node answer `cannot_run:`, so an event that refuses on failure refused there until the node had made the module. A plugin that is not ephemeral still makes the event "cannot run" when its module is missing, and so does an ephemeral one that another plugin of the event depends on
- `Event.register/3` of an ephemeral plugin whose record another node already wrote rebuilds the event, so the node that just made the module runs it at once
- Two nodes that register one plugin at the same moment write one record. Each looked for the plugin before it wrote, so both wrote one, and the plugin ran twice for each call. The look and the write are one transaction now (`MishkaInstaller.Helper.Record.store_unique/3`). A table that already holds a plugin twice keeps one record at its next registration

### Changed:

- `plug` is `~> 1.21`: 1.21.0 keeps uploaded files from other local users (CVE-2026-155471). The rest of the lock is on the newest Hex releases

# Changelog for MishkaInstaller 0.1.19

### Added:

- `MishkaInstaller.Event.Discovery` lists every event a project fires, read from its compiled `.beam` files with `:beam_disasm`, so the callers need no change and a release build (stripped of debug info) works. It finds a string literal at `Hook.call/2,3` and `Hook.call!/2,3`, wrappers of the hook across modules and apps (also from inside a closure, at any argument position), zero-arity name functions (`Events.order_paid()`), names saved in a stack register across other calls, and names a `case` picks between literals. Only modules whose import table names the hook or a wrapper are disassembled, and a module whose `md5` did not change is not read again
- `events/0`, `fetch/1` and `by_app/1` are one `:persistent_term` read; `refresh/0` scans again; `scan/1` reads another build's `lib` folder. The scan runs in its own process under the installer's supervisor at boot, after an extension is installed or uninstalled, and when the names a plugin gives on the new `"mishka_installer:event:discovery"` event change. That event is how a project adds names built at run time. `[:mishka_installer, :event, :discovery, :start | :stop]` report each scan with its module counts and duration
- On a CMS build with 14 apps that depend on the installer (2,874 modules), a scan disassembles 177 modules and finds 320 events: 0.9 s cold in a running node and 56 ms again when nothing changed, since a loaded module's `md5` costs no file read; 1.0 s cold and 0.65 s again with `scan(lib_dir:)` on the build folder, which reads every file for its `md5`
- `Event.register/3` takes `ephemeral: true` for a plugin whose module lives only in the node's memory (one defined at run time). It is kept as an entry of `extra`, so the stored record keeps its shape, and `Event.ephemeral?/1` reads it. When a node boots without its module, it is dropped like any gone plugin but with a debug line instead of the "no longer has this module" warning, and `[:mishka_installer, :event, :unregistered_gone]` carries `ephemeral: true`

### Changed:

- `guarded_struct` is `~> 0.1.12`, so the plugin and event structs are built on its newest release
- The lock is on the newest Hex releases: `plug` 1.20.6, `mint` 1.12.0, `yaml_elixir` 2.13.1 (a dev and test dependency; 2.13 closed EEF-CVE-2026-140436) and `spark` 2.7.12. `mix hex.outdated --all` shows nothing behind and `mix hex.audit` is clean
- Every requirement in `mix.exs` names the newest release on Hex as its floor (`phoenix_pubsub` 2.4.1, `req` 0.7.5, `plug` 1.20.6, `telemetry` 1.4.3, `libgraph` 0.17.1, `credo` 1.7.19, `sobelow` 0.19.0, `mix_audit` 2.1.5, `jump_credo_checks` 0.7.1, `ex_slop` 0.4.5, `ex_dna` 1.6.0, `dialyxir` 1.4.9, `stream_data` 1.4.0), not just its minor

# Changelog for MishkaInstaller 0.1.18

### Security:

- An extension archive that would unpack past `max_bytes` bytes (default 500 MB) or `max_entries` files (default 10 000), or that holds a link, a device or a fifo, is refused before anything is written. A gzip archive is inflated only up to the limit, so a decompression bomb never fills memory or disk. Set the limits with `config :mishka_installer, :archive_limits, max_bytes: ..., max_entries: ...`

### Changed:

- `guarded_struct` is `~> 0.1.11`, so the plugin and event structs are built on its newest release. The rest of the lock (`plug` 1.20.4, `ex_doc` 0.40.5, `spark` 2.7.10 and the other dependencies) is already on the newest Hex releases

# Changelog for MishkaInstaller 0.1.17

### Changed:

- `guarded_struct` is `~> 0.1.10`, and the lock is on the newest Hex releases, `plug` 1.20.4 (which closes EEF-CVE-2026-120287) and `ex_doc` 0.40.5

# Changelog for MishkaInstaller 0.1.16

### Added:

- `Hook.call/3` and `call!/3` take `raised:`, the answer when a plugin of the event raises or
  replies with something other than `{:reply, _}` or `{:reply, :halt, _}`. The plugins after it do
  not run. Without it the call answers the state it was given, as before. The log line names the
  event and carries the stacktrace, so it shows the plugin that raised
- `MishkaInstaller.Event.PluginSupervisor` runs a list of plugins as one `:one_for_one` group in
  your own tree, with its own `:max_restarts`/`:max_seconds`: a burst of plugin deaths stops only
  the group, and its parent starts it again. Its docs and `Hook`'s new "Supervision" section say
  what happens when a plugin process dies

### Changed:

- `Hook.call/3` runs a compiled event with one `:persistent_term` read and no export check:
  `ModuleStateCompiler.event_module/1` finds a module only while it is loaded, and `purge/1` takes
  the event out of it before deleting the code. `compile_initialize?/1`, `safe_initialize?/1`,
  `Hook.profile/2`, `Hook.event_health/2` and the event handler's rebuild check read the same lookup
- An event's compiled `call/2` reads `meta` only when one of its plugins takes it with `call/2`, and
  a call with no args answers what the chain answered without scanning them. On an Apple M4, a chain
  of 5 plugins went from 58 ns to 38 ns a call (`bench/hook_call.exs`)
- An event's module runs its chain as one private step function per plugin instead of nested
  `case`s, so building it takes time linear in the chain: 99 plugins went from 2.5 s to 0.22 s,
  25 from 258 ms to 69 ms, with `Hook.call/3` as fast
- A plugin's `config/0` is one literal built when the plugin compiles, so `config/1`, which every
  lifecycle function and status poll reads, no longer merges a keyword list on each call (115 ns
  to 13 ns)
- The registry reads `Event.get/0`, `get/1`, `get/2`, `group_events/1` and `Installer.get/0`,
  `get/1`, `get/2` are dirty reads through `Transaction.dirty/1`: an ETS lookup on the node's copy
  of the table instead of a transaction. They take no lock, so they never queue behind Mnesia's
  transaction and lock managers or wait for a status write that holds the record, and they still
  answer `[]`, `nil` or the error tuple while Mnesia is stopped. A record becomes its struct in one
  map build. `Event.get(:name, plugin)` went from 7.5 µs to 0.9 µs, and 16 readers at once from
  5.5 µs to 0.7 µs a read. `Event.dirty_get/2` is now the same read as `get(:name, _)`

### Fixed:

- `return: false` answers the plugins' result, like no `:return` at all; only `return: true`
  answers the state given. Every value but `nil` acted as `true` before. Anything but a boolean
  raises an `ArgumentError` naming the option

- A bad `:private` option is the caller's `ArgumentError`, not a plugin crash. The compiled
  `call/2` finishes (`:return`, `:private`) in the `else` of its `try`, outside the plugin rescue,
  so `private: 5` no longer gets logged as "a plugin raised" with the plugins' result lost.
  `private` is a map or a keyword list and merges into either result shape: `private: [x: 1]`
  into a map result raised before

- `Hook.call/3` and `call!/3` with `args` that are not a list (`nil`, a map, a string) raise an
  `ArgumentError` that names them, before any plugin runs. They raised a `FunctionClauseError`
  inside the chain, which the plugin rescue then logged as a plugin crash and hit again while
  reading `:raised`. The compiled `call/2` takes only a list

- A rebuild drops every slot module of the event that no process runs any more, except the one
  that answered until that rebuild, so slots no longer pile up after callers outlived builds.
  `purge/1` also drops the event's name and slot keys once nothing runs its modules

- An event's compiled chain holds only `:started` and `:restarted` plugins, as the `Hook` status
  table says. A `:registered` plugin, stored but never started, ran in the chain before; it now
  joins it when it starts. A plugin process starts itself after it registers, and boot starts every
  plugin that is not stopped, so this changes only code that registers a plugin and rebuilds its
  event without starting it: call `start/0` (or `Event.start/3`) after `register/0` there.
  `Event.plugin_status/1` is gone

- Building an event prints no `the following clause will never match` warning for a plugin that
  always replies `{:reply, state}`: the chain calls each plugin through `apply/3` with literal
  arguments, the same direct call in the BEAM, which the type checker does not read

- Rebuilding an event no longer kills a caller that is still running an earlier version, for
  example a request waiting inside a slow plugin while the event is rebuilt twice. Loading a module
  over an old version that a process still runs kills that process, and `purge_create/3` also
  purged hard before each build. `create/3` now loads a new version into the event's own module
  name only when no process runs its old version (`:code.soft_purge/1`), and otherwise into the
  next free slot (`ModuleStateCompiler.State1.YourEvent`, ...); `event_module/1` points at it.
  `purge/1` drops only versions nothing runs. Nothing is purged hard any more
- A plugin process no longer crashes once a second while Mnesia is stopped. Its status poll copies
  the status the plugin has in its event's compiled chain instead of reading Mnesia, so it costs no
  Mnesia read per plugin per tick

# Changelog for MishkaInstaller 0.1.15

### Security:

- A download no longer follows redirects off the hosts it may use. `Downloader` follows `Location`
  by hand, at most 3 times; every hop must be `https`, and its host the host of the first URL, a
  host of `config :mishka_installer, :allowlist, url_hosts: [...]`, or, for a URL on
  `github.com`/`api.github.com`, GitHub's release CDN (`release-assets.githubusercontent.com`,
  `objects.githubusercontent.com`)
- A `:url` install and `Downloader.download(:url, ...)` accept an `https` URL only; `http://`,
  `file://` and a URL without a host are refused before a request is made
- `:path` installs must be below the extensions directory: a sibling folder that shares its name as
  a prefix (`extensions-old`) and the directory itself were accepted before. `package_dir/2` takes
  `"<app>-<version>"` as one path segment, so a version such as `"0.1.0/../other-2.0.0"` can no
  longer point `uninstall/1` at another package
- An app name ends at `\z`: `"foo\n"` matched the `$` of the name pattern. `Installer.write/1` and
  `write/3` refuse a record whose `app` is not a valid name
- Boot replay rebuilds the `ebin` path from the extensions directory and the record's app and
  version, after the name and protected-app checks of `install/1`; the `prepend_paths` of a record
  are no longer put on the code path
- `Hook.call/3`, `call!/3`, `profile/2` and `event_health/2` no longer create an atom or a
  `:persistent_term` key for an event name. `ModuleStateCompiler.event_module/1` is the read-only
  lookup; `create/3` and `purge_create/3` are the only functions that create them
- GitHub installs check `path` (`"owner/repo"`), `tag` and `asset` (letters, digits and `. _ + -`)
  before they reach a URL, and the asset URL the API answers with must be an `https` URL on
  `github.com`
- `ModuleStateCompiler`'s `create/3` no longer hands the `CompileError` description to its caller
- `plug_crypto` 2.2.1 replaces the release that showed the secret key base in stack trace arguments
  (EEF-CVE-2026-105963)

### Added:

- `config :mishka_installer, :allowlist, require_checksum: true` refuses a remote install that has
  no `checksum`; without it such an install logs a warning
- `MishkaInstaller.Helper.Extra.isolate/1` runs a function in a process that ends with its caller
  and answers `{:ok, result}` or `{:exit, reason}`
- `MishkaInstaller.Helper.Record` holds the Mnesia record functions `Event` and `Installer` shared
- `ModuleStateCompiler.event_module/1` and `finish_call/3`

### Changed:

- `Downloader.download/2` and a `:url` install refuse `http://`, and a redirect to a host outside
  the first URL's host, `url_hosts` and GitHub's release CDN is an `{:error, ...}`: a download that
  relied on such a redirect needs that host in `url_hosts`
- `Hook.run_health/2` answers `{:error, {:exit, {exception, stacktrace}}}` for a probe that raises,
  where it answered `{:error, {:raised, exception}}`
- Every dependency is at its latest release: `html_sanitize_ex` 1.5.6, `jump_credo_checks` 0.7.1,
  `sobelow` 0.18.1, `spark` 2.7.9 and `splode` 0.3.3 among them. The release runs on Erlang 29.1.2
  and Elixir 1.20.5 with the temporary OTP 29.0.5 pin removed, and the oldest supported pair,
  Elixir 1.17.1 with OTP 27.0, stays in the test matrix
- The code passes `mix ci`: `hex.audit` and `deps.audit` first, then compile with warnings as
  errors, format, credo, sobelow, dialyzer, ex_dna and the tests. Related functions of `Event`,
  `Installer` and `Hook` are split into small steps, and the moduledocs of `Hook` and
  `LibraryHandler` start with what they do. The tests no longer race the processes they stop
- A GitHub Actions workflow runs `mix hex.audit` on pull requests, master and every day and sends
  its report to code scanning, the CI workflow runs `mix deps.audit`, Dependabot checks the Hex
  dependencies and the Actions every week, and Hex dependency graph submission feeds GitHub's
  dependency graph. Workflows that never write get a read-only `GITHUB_TOKEN`
- The package links point to mishka.tools, the official docs, the sponsors and the contributors

### Fixed:

- A failed download is `{:error, [%{action: :download}]}`; a refused connection or a timeout
  raised `Req.TransportError` and, from `CompileHandler`, crashed the queue
- `LibraryHandler.read_app/2` answers an error for an `.app` file that is not valid UTF-8
- `Installer.install/1` no longer changes the working folder of the node, and no longer fails with
  `FunctionClauseError` when no project path is set
- `Installer.write/3` reads the record under a lock inside the transaction, as `Event.write/3`
  does, so two writers cannot lose one another's fields
- `LibraryHandler.extract/3` takes a single folder name
- `Installer.unique/2` says "library", not "event"
- A module of an event that cannot be built is `{:error, [%{action: :compile}]}`, built in an
  isolated process, with no `rescue`; `EventHandler` marks the `:compile` telemetry event `:error`
  for it. `Hook.profile/2` and the health probe have no `rescue` either: a probe that raises is
  `{:error, {:exit, reason}}`, no longer `{:error, {:raised, exception}}`

- Upgrading an installed app keeps the `inserted_at` of its record. The update of 0.1.14 wrote the
  new install's `inserted_at` over it; only `updated_at` moves now, and the record keeps the time
  it was first installed

# Changelog for MishkaInstaller 0.1.14

### Fixed:

- A `version:` that is not a semantic version no longer crashes `Installer.install/1`. With an app
  of that name already loaded, a version such as `"1.0"` raised `Version.InvalidVersionError` from
  the comparison with the running app; with none loaded, it was installed as it was. Both versions
  are now parsed with `Version.parse/1`. Through `install/1` a bad `version:` is refused first,
  by the builder, with `{:error, [%{field: :version, action: :semver, ...}]}`; a direct call to
  `LibraryHandler.compare_version_with_installed_app/2` answers
  `{:error, [%{field: :version, action: :compare_version_with_installed_app, ...}]}`, or
  `field: :app` when the loaded app's own `vsn` is not one
- Upgrading an installed app updates its record instead of writing a second one. `update_or_write/2`
  looked the record up by id with the app's name, found nothing, and wrote a new record with the
  same app every time, so `get(:app, ...)` could answer either one and `uninstall/1` removed only one

### Changed:

- **(BREAKING CHANGE)** The installer's `version` field is validated as a semantic version
  (`MAJOR.MINOR.PATCH`, with optional pre-release and build). `builder/1`, `write/1`, `install/1`
  and `async_install/1` refuse anything else with
  `{:error, [%{field: :version, action: :semver, ...}]}` before anything is installed

# Changelog for MishkaInstaller 0.1.13

### Fixed:

- A plugin removed or renamed in a newer version of its extension no longer takes its event down.
  Its registration outlived its module in Mnesia, so the event compiled to a stub that ran none of
  the plugins that were still there, until the record was unregistered by hand. On boot, once the
  run-time extensions are loaded and before the events start, every plugin whose extension's
  application is loaded and no longer has its module is now unregistered, with a warning, so
  whatever depended on it is held as `unregister/3` holds it
- A plugin whose application is not loaded is left as it was: its event still runs none of its
  plugins, since that extension may still be on its way in — and compiling an event to that stub now
  logs an error naming the plugins it is waiting for, once per compile, where before it was silent
- An event whose state is not a list, a map, `{:ok, _}` or `{:error, _}` — a LiveView callback's
  `{:noreply, socket}` or `{:ok, socket, layout: ...}`, a binary — now comes back as its plugins left
  it. The compiled chain had no clause for it: every call raised inside it, logged
  `plugin pipeline raised`, and answered the state it was handed, so what the plugins returned was
  thrown away — and an event left with no plugins logged that error on every call

### Changed:

- **(BREAKING CHANGE)** An event that cannot run — one of its plugins is started but not loaded —
  now answers `Hook.call/3` and `Hook.call!/3` with the state they were given, or with the answer
  named in their new `cannot_run:` option, instead of
  `{:error, [%{action: :call, field: :event, plugins: [...]}]}`. Every caller had to tell that error
  apart from its plugins' answer before it could go on without them; a caller whose decision must
  refuse when its plugins cannot run, such as a security gate, now names its refusal:
  `Hook.call("auth:gate:check", gate, cannot_run: %{gate | allowed?: false})`. An event whose
  plugins all run ignores the option

### Features:

- `cannot_run:` option on `MishkaInstaller.Event.Hook.call/3` and `MishkaInstaller.Event.Hook.call!/3`
- `MishkaInstaller.Event.Event.unregister_gone/1`
- `[:mishka_installer, :event, :unregistered_gone]` telemetry for each plugin unregistered this way,
  with `:plugin`, `:event` and `:extension`

# Changelog for MishkaInstaller 0.1.12

### Fixed:

- Two advisories in the dependency tree, both already fixed upstream and both reached only by
  updating: `hpax` 1.0.3 -> 1.0.4 (EEF-CVE-2026-58226, HIGH — unauthenticated denial of service via
  unbounded HPACK integer decoding) and `html_sanitize_ex` 1.5.1 -> 1.5.5 (EEF-CVE-2026-68750 and
  EEF-CVE-2026-68749, both HIGH, plus three lower ones)

### Changed:

- **(BREAKING CHANGE)** `req` is now `~> 0.7`, up from `~> 0.6.1`. The old requirement was not just
  this library's business: hex resolves a single `req` for the whole dependency tree, so no
  application depending on this one could raise `req` in any of its own `mix.exs` files —
  resolution failed outright rather than choosing a side. Nothing here uses what 0.7 changed
  (`current_request_steps`, and the `run_finch` / `put_plug` / `run_plug` steps that became adapter
  modules); the whole Req surface is `Req.request!/1` and a `%Req.Response{}` match
- Dependency floors raised to what is actually resolved and tested: `phoenix_pubsub ~> 2.3`,
  `plug ~> 1.20`, `guarded_struct ~> 0.1.1`
- `read_app/2`'s test no longer pins the version of the library it reads, so a dependency bump stops
  failing a test that is really about parsing an `.app` file

# Changelog for MishkaInstaller 0.1.11

### Features:

- Add `MishkaInstaller.Event.Event.enable/2` (and `enable/0` on a Hook plugin) as the explicit
  inverse of `stop/3`, and the **only** transition out of `:stopped`
- Disabling, unregistering or holding a plugin now holds everything that depends on it,
  transitively and across events, and switching it back on releases them again — no plugin
  anywhere keeps a list of its dependents (`Event.sync_dependents/2`, `Event.dependents/1`)
- `register/3` is an upsert on the plugin name: the fields declared in code (`:priority`,
  `:extra`, `:depends`) are re-applied on every boot, the runtime ones (`:id`, `:status`,
  `:inserted_at`) are preserved

### Fixed:

- A status change is now durable: lifecycle writes commit with
  `MishkaInstaller.Helper.MnesiaAssistant.Transaction.durable_transaction/1` (sync commit + log
  flush), so a plugin an operator disabled stays disabled after an unclean shutdown. Previously
  the write only reached the disk on Mnesia's periodic dump (three minutes by default) and a node
  that died in between came back with the plugin re-enabled
- The generated `is_changed?/1` compares the incoming chain with the compiled one by equality
  instead of testing for a subset, so a plugin **leaving** an event (stopped, held, unregistered)
  rebuilds the chain immediately instead of running until the next boot
- `restart/3` checks every condition before it writes: a failed restart no longer leaves a status
  behind that the compiled chain disagrees with, and it can no longer re-enable a stopped plugin
- `stop/3` accepts a `:held` plugin, so a plugin blocked by a missing dependency can still be
  switched off by an operator
- Dependency resolution no longer promotes a plugin without looking at its own status, so a
  disabled plugin is never resurrected by one of its dependencies starting
- A plugin held at boot because a dependency on **another** event had not started yet is now
  released when that dependency starts, instead of staying dark until the next restart

### Breaking:

- `restart/3` returns an error for a `:stopped` plugin; use `enable/2` to switch it back on
- Registering an already-registered plugin updates the row instead of inserting a second one
- Statuses of dependent plugins now change on their own when a dependency is stopped or started

# Changelog for MishkaInstaller 0.1.10

### Fixed:

- Log an error when a Hook's boot registration fails (previously only a `:register_error`
  broadcast that nothing listens to by default — e.g. a plugin whose `priority` breaks the
  0..100 contract was rejected invisibly and sat dormant with no record).

# Changelog for MishkaInstaller 0.1.9

### Fixed:

- Self-heal plugins stuck in `:registered` limbo: a Hook whose stored record says `:registered`
  (its very first `start` never completed — e.g. an interrupted boot between the two Mnesia
  writes) is now started again at boot instead of silently staying dormant forever. `:stopped`
  and `:held` records are still respected — the operator's switch survives restarts.

# Changelog for MishkaInstaller 0.1.8

### Features:

- Add optional :meta arg passing read-only context to `call/2` plugins

# Changelog for MishkaInstaller 0.1.7

### Changed:

- `guarded_struct` is `~> 0.1.0`, the stable release that follows `0.1.0-beta.8`

# Changelog for MishkaInstaller 0.1.6

### Features:

- Rework the Installer to load **pre-built `ebin`** artifacts at runtime (`:path`, `:url`, `:github_tag`, `:github_latest_release`) with no `mix`/source compilation — release-safe [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add a `Req`-based `Downloader` for `:url`/`:github_tag`/`:github_latest_release` artifact downloads [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add an install allow/deny policy via `config :mishka_installer, :allowlist` (`url_hosts`, `github_repos`, `protected_apps`) [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add optional SHA-256 `checksum:` verification for downloaded artifacts [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Replay installed apps on boot via `Installer.CompileHandler` — re-load and start from disk + Mnesia, working in a release's embedded code-loading mode [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add a plugin health-check system: optional `health_check/0` plus `Hook.plugin_health/2`, `event_health/2`, and `health/1` [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add the optional `on_dependency_error/1` Hook callback for reacting to registration/dependency errors [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add `Hook.profile/2` to measure each plugin's run time in a compiled event chain [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add dynamic Mnesia cluster membership to `MnesiaRepo` (auto/seed/join, `disc_copies`, node up/down handling) [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add a volume-friendly, configurable `:extensions_path` and Mnesia dir, a Production deployment guide, and a real `mix release` start/restart test [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Add `lib/helper` utilities (`Helper.Extra`, `Helper.UUID`) and `QueueAssistant` [#102](https://github.com/mishka-group/mishka_installer/pull/102)

### Refactors:

- Unroll the plugin call chain at compile time in `ModuleStateCompiler` (direct dispatch, `{:reply, state}` continue / `{:reply, :halt, state}` halt) and memoize the event→module mapping in `:persistent_term` for the hot `Hook.call/3` path [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- **Breaking** — move the Mnesia helpers under the `Helper` namespace: `MishkaInstaller.MnesiaAssistant.*` → `MishkaInstaller.Helper.MnesiaAssistant.*` (now in `lib/helper/`) [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- **Breaking** — make the installer allowlist **fail-closed**: an empty/absent `url_hosts`/`github_repos` now blocks remote installs (local `:path` installs are unaffected) [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Remove the legacy runtime-compilation path (`System.cmd`/`Port` running `mix deps.get`/`compile`) and `installer/collect.ex` [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Slim the `Hook` macro to thin delegators (logic centralized in `Event.Hook`) and explicitly load installed app modules for release (embedded) mode [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Expand the test suite with real/dynamic tests (real Hook GenServers, real Mnesia, `Req.Test`) and raise coverage [#102](https://github.com/mishka-group/mishka_installer/pull/102)

### Bugs:

- Fix dependency auto-start: lifecycle broadcasts carried empty data, so a `:held` plugin never auto-started when the dependency it waited on activated [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Fix infinite recursion in `Helper.MnesiaAssistant.Error.error_description/2` on an unknown aborted-tuple reason [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Fix path traversal: reject an `app`/`version` whose resolved package path escapes the extensions directory before any `File.rm_rf!`/`rename`/extract (install and uninstall) [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Fix tar-slip: reject archive members with absolute or `..` paths before extraction [#102](https://github.com/mishka-group/mishka_installer/pull/102)
- Fix `@impl`/deprecation/codegen warnings (declare `on_dependency_error/1`, `module.initialize?()` parens, generated `:halt` clause) [#102](https://github.com/mishka-group/mishka_installer/pull/102)


# Changelog for MishkaInstaller 0.1.5

### Changed:

- `mishka_developer_tools` is `~> 0.1.10` and `guarded_struct` is `~> 0.0.5`

# Changelog for MishkaInstaller 0.1.4

### Changed:

- Dependencies are updated to `phoenix_pubsub` 2.2, `req` 0.5.17, `plug` 1.19, `telemetry` 1.4,
  `ex_doc` 0.40 and `hex_core` 0.15

# Changelog for MishkaInstaller 0.1.3

### Changed:

- Hook registration is lazy instead of forced when a Hook starts
- A plugin module that has no `call/2` hands back the data it was given, where it answered
  `{:error, :undefined_function_error}`
- `mishka_developer_tools` is `~> 0.1.9`

# Changelog for MishkaInstaller 0.1.2

### Fixed:

- Elixir 1.18 works: the Hook keeps only the project settings that can be serialized at compile time

### Changed:

- **(BREAKING CHANGE)** Elixir `~> 1.17` is required
- `req` is `~> 0.5.15`, `plug` is `~> 1.18.1` and `guarded_struct` is `~> 0.0.4`

# Changelog for MishkaInstaller 0.1.1

### Global

- [x] Add `guarded_struct` dep
- [x] Update all deps and test for Elixir 1.17.2

### Improvement:

- [x] Add `callbacks` and `behaviour` to Hook macro [Link](https://github.com/mishka-group/mishka_installer/commit/faee57ab069cf0b5dd09e6f93c35cf8978ad9e2d)


# Changelog for MishkaInstaller 0.1.0

> Kindly ensure that the MishkaInstaller Library is updated as quickly as feasible. This version includes rewriting whole project. It should be noted we do not support previous versions.

You will see that this version of the project has undergone a total overhaul, and the strategy that was taken to it has been radically altered.

Because of this, it is not possible to write down the details, and each area has its own document that you are able to study thoroughly.

- Based on: https://github.com/mishka-group/mishka_installer/pull/99

# Changelog for MishkaInstaller 0.0.4

### Added:

- `MishkaInstaller.Helper.LibraryMaker` downloads an extension from GitHub or Hex and extracts it
- The dashboard installs an extension from an uploaded archive, a git URL or Hex, can switch an
  extension's status, and shows a description for each dependency
- A plugin can name its owner library, and `get_app_by_extension` hands the Hook actions the
  plugins of one extension

### Changed:

- The runtime sourcing module compiles a dependency outside the user's project and keeps the
  extensions directory outside it too
- The project asks for the user's `PubSub` and times out when the root project's `Repo` is not
  connected
- Every module and function of the library has documentation, with graphs of how the parts connect

### Fixed:

- Installing an extension whose module uses a `__using__` macro as a database
- Installing from an uploaded zip file, and sending an update to an extension installed from a path

# Changelog for MishkaInstaller 0.0.3

### Added:

- Dependencies are installed and updated at run time from `git`, `hex` or an uploaded file, through
  a queue of `Oban` jobs, with an auto update checker and a mix file creator
- A dashboard installs plugins and components, and shows the compiling activities, the installed
  plugins and the list of updates
- Plugins are called from `ETS`, carry read-only private state and parameters, and the behaviour of
  a plugin is optional. A plugin router behaviour was added
- A settings `ETS` that works with an external `Gettext` and `mishka_cms` live settings
- Elixir 1.13.4 and Erlang OTP 25

# Changelog for MishkaInstaller 0.0.2

### Added:

- The `OnUserBeforeLogin` behaviour and its callbacks

### Fixed:

- The `priv` folder is part of the package files, and the Hex docs are built

# Changelog for MishkaInstaller 0.0.1

Initial release.
