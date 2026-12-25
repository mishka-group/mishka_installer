# Events and telemetry of Mishka Installer

What the library itself emits. The events of your app are your own names.

## The one event it fires

| Event | Called with | A plugin answers |
|---|---|---|
| `mishka_installer:event:discovery` | a list of entries, `[]` at first | the list with its own entries added |

It is called when the library looks for events: at boot, after an install, and on `MishkaInstaller.Event.Discovery.refresh/0`. An entry is
`%{event: "shop:order:paid", app: :my_app}`, and may have a `module:`. Use it for names that are made at runtime. A plugin on it must not call
`refresh/0`: the two would wait for each other.

```elixir
defmodule MyApp.Plugins.RuntimeEvents do
  use MishkaInstaller.Event.Hook, event: "mishka_installer:event:discovery"

  def call(entries), do: {:reply, [%{event: "shop:order:paid", app: :my_app} | entries]}
end
```

## Telemetry

Names start with `:mishka_installer`. Where nothing else is said, the measurement is `system_time`. `Hook.call/3` emits nothing: it is the
hot path. Put your own span around a call when you want its time.

| Event | When | Metadata |
|---|---|---|
| `[:mishka_installer, :event, :compile]` | the plugins of an event were compiled into its module | `event`, `result` |
| `[:mishka_installer, :event, :synchronized]` | the events are ready after boot | `node` |
| `[:mishka_installer, :event, :unregistered_gone]` | the record of a plugin whose code is gone was removed | `plugin`, `event`, `extension`, `ephemeral` |
| `[:mishka_installer, :event, :discovery, :start]`, `:stop`, `:exception` | the search for events; `:stop` measures `duration`, `modules`, `disassembled`, `cached`, `events` | `trigger` |
| `[:mishka_installer, :installer, :install]` | an install from the queue (`async_install/1`) ended; a plain `install/1` emits nothing | `app` (`nil` on an error), `result` |
| `[:mishka_installer, :installer, :replay]` | an installed package was loaded again at boot | `app`, `result` |
| `[:mishka_installer, :installer, :blocked]` | an install was refused by the allowlist or a protected name | `kind`, `value` |
| `[:mishka_installer, :mnesia, :init, :start]`, `:stop`, `:exception` | Mnesia boots; `:stop` measures `duration` | `node`; at `:stop` also `result`, `tables` |
| `[:mishka_installer, :mnesia, :table]` | a table was made, loaded or copied | `table`, `status` |
| `[:mishka_installer, :mnesia, :synchronized]` | the store is ready | `node`, `tables` |
| `[:mishka_installer, :mnesia, :health_check]` | from time to time; measures `table_count`, `schema_count` | `node`, `healthy?`, `missing` |
| `[:mishka_installer, :mnesia, :inconsistent_database]` | two parts of a cluster went apart | `node`, `context` |
| `[:mishka_installer, :mnesia, :cluster, :nodeup]` | a node came | `node`, `peer`, `action` |
| `[:mishka_installer, :mnesia, :cluster, :nodedown]` | a node went | `node`, `peer`, `db_member?` |
