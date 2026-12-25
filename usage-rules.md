# Mishka Installer usage rules

For who uses Mishka Installer in a project, a person or an agent.

An app fires an event by its name, and the plugins registered for that name run in order, each getting what the one before it answered. Plugins are
registered, stopped and removed while the system runs. The same package also loads pre-built packages (`ebin` folders) into a running system or
release. Both keep their records in Mnesia, so no database is needed.

- [Events and telemetry](usage-rules/events.md): what the library itself emits.
- [Settings](usage-rules/settings.md): each key of `config :mishka_installer`.

## A plugin

```elixir
defmodule MyApp.Plugins.WelcomeEmail do
  use MishkaInstaller.Event.Hook,
    event: "after_success_login",
    initial: %{depends: [MyApp.Plugins.LoadProfile], priority: 20}

  def call(entries), do: {:reply, Map.put(entries, :mailed?, true)}
end
```

- `call/1` answers `{:reply, state}`, which goes to the next plugin, or `{:reply, :halt, state}`, which ends the chain. Any other answer counts
  as a failure.
- Write `call/2` in place of `call/1` to also get the `meta:` of the caller.
- `event:` and a `call` are required; without them the module does not compile.
- `initial:` takes `priority` (0 to 100, small first, default 100), `depends` (modules that must be active, and run before it), `extra`
  (a list of your own data) and `ephemeral: true` for a plugin made at runtime, whose record goes when its module does.
- The fields of `initial:` are stored again at every boot, so a new version of a plugin brings its own. The stored status stays.
- A circle in `depends` is refused.

A plugin is an ordinary worker. Put it in your supervision tree, or give a group its own restart budget:

```elixir
children = [
  MyApp.Plugins.LoadProfile,
  {MishkaInstaller.Event.PluginSupervisor,
   name: MyApp.Plugins.Mail, plugins: [MyApp.Plugins.WelcomeEmail]}
]
```

Its process only looks after registering and starting. The plugin runs in the process of the caller, so slow work in `call/1` makes the caller wait:
hand it to a job.

## Firing an event

```elixir
alias MishkaInstaller.Event.Hook

Hook.call("after_success_login", %{user_id: 1})
```

- **An event with no plugins answers its input.** So fire it always, and never ask first whether somebody listens.
- **A plugin that raises, or answers wrongly, ends the chain, and the call answers its input**, as if nothing had run. The exception is
  logged. When the caller must know, it says what to answer: `raised:` for that case, and `cannot_run:` for an event with a plugin that is started
  but whose module is not loaded, where none runs. A plugin registered with `ephemeral: true` is left out instead, on a node without its
  module, unless another plugin of the event depends on it.
- **An event that decides something must refuse on failure:**

  ```elixir
  Hook.call("auth:gate:check", gate,
    cannot_run: %{gate | allowed?: false},
    raised: %{gate | allowed?: false}
  )
  ```

- An `exit` or a `throw` of a plugin, such as a `GenServer.call/2` that runs out of time, is not caught and reaches the caller.
- `private:` (a map or a keyword list) is merged into the result, and no plugin sees it. `return: true` runs the plugins and answers the input.
  `meta:` goes to plugins with `call/2` and is never in the result.
- `Hook.call!/3` raises when the event has no compiled plugins.
- Write the name of the event as a literal at the place that fires it, so that `MishkaInstaller.Event.Discovery` finds it.

## Which events are there

`MishkaInstaller.Event.Discovery.events/0`, `fetch/1` and `by_app/1` list the events the loaded apps fire, read from their compiled code.
`refresh/0` reads again. A name made at runtime is not found: announce it with a plugin on `mishka_installer:event:discovery`
([events](usage-rules/events.md)).

## Switching plugins

Each plugin module has `register/0`, `start/0`, `restart/0`, `stop/0`, `enable/0`, `unregister/0` and `get/0`; `MishkaInstaller.Event.Event` has the
same for a name or a whole event.

| Status | Means |
|---|---|
| `:registered` | stored, not started yet |
| `:started`, `:restarted` | active |
| `:stopped` | an operator switched it off. It stays off through a restart, and only `enable/0` brings it back |
| `:held` | a plugin in its `depends` is not active. It comes back by itself when that one does |

- `restart/0` refuses a stopped plugin.
- To switch a plugin off, call `stop/0`. Ending its process does not: the event keeps running it.
- `unregister/0` removes the record and ends the process.

## Health

`Hook.plugin_health/2`, `Hook.event_health/2` and `Hook.health/1` say whether a plugin is alive, callable and active. A plugin may define
`health_check/0`, which answers `:ok`, `{:degraded, reason}` or `{:error, reason}`. `Hook.profile/2` times each plugin of an event; it really runs
them, so use it in development.

## Installing a package

```elixir
alias MishkaInstaller.Installer.Installer

Installer.install(%{app: "my_plugin", version: "1.0.0", path: "/data/extensions/my_plugin-1.0.0"})
```

- **It loads code with all the rights of your app.** Never pass a visitor's input to it, and offer it only to the highest role.
- The package is built already: an `ebin` folder with its `.beam` files and `<app>.app`, made with the same Erlang/OTP and Elixir as your system.
  Nothing is compiled.
- `type:` is `:path` (the default, a folder inside the extensions folder), `:url`, `:github_tag` (with `tag:`) or `:github_latest_release`; for GitHub
  `path:` is `"owner/repo"`.
- **A download is refused until you allow its host or repo** in `:allowlist`, and it must be `https`. Give a `checksum:` (sha256) with it.
- `version` is a semantic version, and one that is the same or older than what runs is refused.
- `async_install/1` puts it in a queue and answers `:ok` at once: what came out is in telemetry. `uninstall/1` stops and removes it.
- Installed packages are loaded again at every boot. For that, the extensions folder and the Mnesia folder must be on a disk that stays
  ([settings](usage-rules/settings.md)).

## Errors

Every function that can fail answers `{:error, [%{message: _, field: _, action: _}]}`. Match on `action` and `field`; `message` is an English text
for a developer.

## In tests

In the test env the library starts no process but its PubSub. An event nobody compiled answers its input, so most tests need nothing. To test
a plugin alone, call its `call/1`. To test it through the event, start `MishkaInstaller.Event.EventHandler`, then `MishkaInstaller.MnesiaRepo` with
a temporary `mnesia_dir`, then the plugin, in a test that is not `async`. The event is compiled a moment later: wait for
`[:mishka_installer, :event, :compile]`.
