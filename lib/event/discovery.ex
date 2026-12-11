defmodule MishkaInstaller.Event.Discovery do
  @moduledoc """
  Lists every event a project fires, found in its compiled `.beam` files, with no change to the
  code that fires them.

  A tool that offers "pick an event" (an automation builder, an admin screen, a docs page, a doctor
  check) needs the events that exist before any plugin is registered on them. `Hook.call/3` knows
  an event only once a plugin is on it, so Discovery reads the bytecode instead:

  ```elixir
  MishkaInstaller.Event.Discovery.events()
  #=> [%{event: "shop:order:paid", apps: [:shop], modules: [Shop.Checkout],
  #=>    functions: [{Shop.Checkout, :pay, 1}], via: [{Shop.Plugins, :notify, 2}]}, ...]

  MishkaInstaller.Event.Discovery.fetch("shop:order:paid")
  #=> {:ok, %{event: "shop:order:paid", ...}}   # or :error

  MishkaInstaller.Event.Discovery.by_app(:shop)
  #=> [%{event: "shop:order:paid", ...}, ...]

  MishkaInstaller.Event.Discovery.refresh()
  #=> :ok   # scan again now
  ```

  Each entry names the event, the apps and modules that fire it, the functions it is fired from
  (a closure, or the `else` of a `with`, counts as the function it is written in), and `via`, the
  functions the fire sites call: `MishkaInstaller.Event.Hook.call/2` for a direct call, or the
  project's own wrapper.

  ## What it finds

  It reads the `Code`, `ImpT` and `LitT` chunks with `:beam_disasm`, so it works on a release
  build: `mix release` strips the debug info and keeps these. It does not read source code.

  1. The apps it reads are `:mishka_installer` and every loaded app that depends on it, directly
     or through another app.
  2. A module is disassembled only when its import table names `Hook.call/2,3`, `Hook.call!/2,3`
     or a helper (below). The other modules cost one read of their import table.
  3. Each function is walked along its control flow, following what each register may hold. A
     string literal that reaches the event argument of `Hook.call/2,3` or `Hook.call!/2,3` is an
     event, also when it was saved in a stack register across other calls, or picked by a `case`
     or an `if` between literals.
  4. A helper is a function that hands one of its own arguments on to the hook, or to another
     helper, at the event position, also from inside a closure it creates. Helpers are found
     until nothing new joins, across modules and apps, so a wrapper such as
     `MyApp.Plugins.notify(event, payload)` counts with no change to it or to its callers, and so
     does a wrapper of that wrapper.
  5. A name function, a zero-arity function that answers a literal (`Events.order_paid()`), or
     another name function, stands for that literal. Its module is read even when it does not
     import the hook.

  ## What it cannot find

  A name that only exists at run time is not in the bytecode: one built by interpolation
  (`"\#{app}:after_\#{action}"`), read from a map, a list, the database or the config, or passed
  through `apply/3` or an anonymous function the caller hands in. These are skipped, never guessed.

  ## Names built at run time

  A project adds such names with a plugin on the `"mishka_installer:event:discovery"` event.
  Discovery calls it on every scan with the list found so far; the plugin answers it with its own
  entries added. An entry is a map with `:event` (a string) and `:app` (an atom), and may carry a
  `:module`:

  ```elixir
  defmodule MyApp.RuntimeEvents do
    use MishkaInstaller.Event.Hook, event: "mishka_installer:event:discovery"

    @impl true
    def call(entries) do
      names = for action <- MyApp.actions(), do: %{event: "my_app:after_\#{action}", app: :my_app}
      {:reply, entries ++ names}
    end
  end
  ```

  An event that only this source gives has empty `:modules`, `:functions` and `:via`. An entry
  that is not such a map is skipped with a warning. The plugin runs in the Discovery process, so it
  must not call `refresh/0` itself. When the names it gives change, call `refresh/0`.

  ## When it scans

  The installer's own supervisor starts Discovery. Its first scan runs after the supervisor has
  started it, in its own process, so the boot does not wait on it; until it ends `events/0`
  answers `[]`. It scans again on `refresh/0`, after `MishkaInstaller.Installer.Installer`
  installs or uninstalls an extension, and when the plugins of
  `"mishka_installer:event:discovery"` change.

  A module whose `md5` has not changed since the last scan is not read again: its import table
  and what its functions call are kept per module. When the result is the same, the stored one is
  kept as it is.

  ## Reading

  `events/0`, `fetch/1` and `by_app/1` are one `:persistent_term` read each, with no message to any
  process and no query. `MishkaInstaller.Event.Hook.call/3` does not use Discovery and costs the
  same as without it.

  ## Telemetry

  - `[:mishka_installer, :event, :discovery, :start]` when a scan starts. Measurements:
    `:system_time`, `:monotonic_time`. Metadata: `:trigger` (`:boot`, `:refresh`, `:install`,
    `:uninstall` or `:runtime`).
  - `[:mishka_installer, :event, :discovery, :stop]` when it ends. Measurements: `:duration`,
    `:monotonic_time`, `:modules` (the modules of the apps read), `:disassembled` (read in full
    this time), `:cached` (kept from the last scan) and `:events`. Metadata: `:trigger`.
  """
  use GenServer
  require Logger
  alias MishkaInstaller.Event.Discovery.Bytecode
  alias MishkaInstaller.Event.Hook

  @runtime_event "mishka_installer:event:discovery"
  @index_key {__MODULE__, :index}
  @telemetry [:mishka_installer, :event, :discovery]
  @hooks for name <- [:call, :call!],
             arity <- [2, 3],
             into: %{},
             do: {{Hook, name, arity}, %{0 => {Hook, name, arity}}}
  @empty %{events: [], by_event: %{}, by_app: %{}}

  @type entry :: %{
          event: String.t(),
          apps: [atom()],
          modules: [module()],
          functions: [mfa()],
          via: [mfa()]
        }

  @typedoc """
  Where the modules are read from: the loaded apps (the default), a build's `lib` folder
  (`lib_dir: "_build/prod/lib"`), or compiled modules in memory (`beams: [{app, binary}]`).
  """
  @type option :: {:lib_dir, Path.t()} | {:beams, [{atom(), binary()}]}

  ####################################################################################
  ######################## (▰˘◡˘▰) Public APIs (▰˘◡˘▰) #########################
  ####################################################################################
  @doc """
  The events found by the last scan, sorted by name. `[]` until the first scan ends.
  """
  @spec events() :: [entry()]
  def events(), do: index().events

  @doc """
  The entry of one event, or `:error` when no scan has found it.
  """
  @spec fetch(String.t()) :: {:ok, entry()} | :error
  def fetch(event), do: Map.fetch(index().by_event, event)

  @doc """
  The events one app fires, sorted by name.
  """
  @spec by_app(atom()) :: [entry()]
  def by_app(app), do: Map.get(index().by_app, app, [])

  @doc """
  Scans again now and answers once the new list is readable, for example after code was loaded
  by hand. A scan that runs already ends first; modules that did not change are not read again.
  """
  @spec refresh() :: :ok
  def refresh(), do: GenServer.call(__MODULE__, :refresh, :infinity)

  @doc """
  Scans once in the calling process and answers the list, without storing it or using the cache.

  It is for tools that read another build, such as a release folder before it is deployed:

  ```elixir
  MishkaInstaller.Event.Discovery.scan(lib_dir: "_build/prod/lib")
  ```

  With no option it reads the loaded apps, as the running scan does.
  """
  @spec scan([option()]) :: [entry()]
  def scan(opts \\ []) do
    {entries, _cache, _stats} = run(opts, %{})
    entries
  end

  ####################################################################################
  ######################## (▰˘◡˘▰) Init data (▰˘◡˘▰) #######################
  ####################################################################################
  @doc false
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    MishkaInstaller.subscribe("installer")
    MishkaInstaller.subscribe("event")
    {:ok, %{opts: opts, cache: %{}}, {:continue, :boot}}
  end

  @impl true
  def handle_continue(:boot, state), do: {:noreply, publish(state, :boot)}

  @impl true
  def handle_call(:refresh, _from, state) do
    new_state = publish(state, :refresh)
    {:reply, :ok, new_state}
  end

  @impl true
  def handle_info(%{channel: "installer", status: status}, state)
      when status in [:install, :uninstall],
      do: {:noreply, publish(state, status)}

  def handle_info(%{channel: "event", status: :purge_create, data: @runtime_event}, state),
    do: {:noreply, publish(state, :runtime)}

  def handle_info(_message, state), do: {:noreply, state}

  defp publish(state, trigger) do
    cache =
      :telemetry.span(@telemetry, %{trigger: trigger}, fn ->
        {entries, cache, stats} = run(state.opts, state.cache)
        new_index = build_index(entries)
        if new_index != index(), do: :persistent_term.put(@index_key, new_index)
        {cache, Map.put(stats, :events, length(entries)), %{trigger: trigger}}
      end)

    %{state | cache: cache}
  end

  defp index(), do: :persistent_term.get(@index_key, @empty)

  defp build_index(entries) do
    by_app =
      for entry <- entries, app <- entry.apps, reduce: %{} do
        acc -> Map.update(acc, app, [entry], &[entry | &1])
      end

    %{
      events: entries,
      by_event: Map.new(entries, &{&1.event, &1}),
      by_app: Map.new(by_app, fn {app, list} -> {app, Enum.reverse(list)} end)
    }
  end

  ####################################################################################
  ############################ (▰˘◡˘▰) Scan (▰˘◡˘▰) ############################
  ####################################################################################
  defp run(opts, cache) do
    sources = sources(opts)
    local = sources |> Map.new(&{&1.module, true}) |> Map.put(Hook, true)

    {modules, cached} =
      Enum.reduce(sources, {%{}, 0}, fn source, {acc, cached} ->
        case read(source, Map.get(cache, source.module), local) do
          {:cached, module} -> {Map.put(acc, source.module, module), cached + 1}
          {:read, module} -> {Map.put(acc, source.module, module), cached}
          :error -> {acc, cached}
        end
      end)

    {modules, picked, helpers, disassembled} = pick(modules, %{}, @hooks, 0)
    found = fired(modules, picked, helpers)
    entries = found |> merge_runtime() |> entries()

    new_cache = Map.new(modules, fn {module, data} -> {module, Map.drop(data, [:ref, :app])} end)
    stats = %{modules: length(sources), disassembled: disassembled, cached: cached}
    {entries, new_cache, stats}
  end

  # A module's md5, its imports of the scanned modules, and (once it is picked) its summary. The
  # cached copy is kept when the md5 is the same; otherwise the beam is read again.
  defp read(%{md5: md5} = source, %{md5: md5} = cached, _local) when is_binary(md5),
    do: {:cached, Map.merge(cached, %{app: source.app, ref: source.ref})}

  defp read(source, cached, local) do
    with {:ok, binary} <- beam_binary(source.ref),
         {:ok, {module, md5}} <- :beam_lib.md5(binary) do
      case cached do
        %{md5: ^md5} ->
          {:cached, Map.merge(cached, %{app: source.app, ref: source.ref})}

        _ ->
          {:read,
           %{
             md5: md5,
             app: source.app,
             ref: source.ref,
             summary: nil,
             imports: imports(binary, module, local)
           }}
      end
    else
      _ -> :error
    end
  end

  defp beam_binary(binary) when is_binary(binary), do: {:ok, binary}
  defp beam_binary({:path, path}), do: File.read(path)

  defp beam_binary({:module, module, ebin}) do
    with {:error, _} <- File.read(Path.join(ebin, Atom.to_string(module) <> ".beam")),
         path when is_list(path) <- :code.which(module) do
      File.read(path)
    end
  end

  defp imports(binary, module, local) do
    case :beam_lib.chunks(binary, [:imports]) do
      {:ok, {^module, [imports: imports]}} ->
        Enum.filter(imports, fn {target, _, _} -> Map.has_key?(local, target) end)

      _ ->
        []
    end
  end

  # Picks the modules that import the hook or a helper, and the modules of the name functions the
  # picked ones use, until no module joins. Helpers are found again over everything picked.
  defp pick(modules, picked, helpers, disassembled) do
    wanted =
      for {module, data} <- modules,
          not Map.has_key?(picked, module),
          Enum.any?(data.imports, &Map.has_key?(helpers, &1)),
          into: %{},
          do: {module, true}

    wanted = Map.merge(wanted, name_modules(modules, picked, helpers))

    if map_size(wanted) == 0 do
      {modules, picked, helpers, disassembled}
    else
      {modules, count} =
        wanted |> Map.keys() |> Enum.reduce({modules, disassembled}, &summarize/2)

      picked = Map.merge(picked, wanted)
      pick(modules, picked, grow(functions(modules, picked), @hooks), count)
    end
  end

  defp summarize(module, {modules, count}) do
    case Map.fetch!(modules, module) do
      %{summary: nil, ref: ref} = data ->
        {Map.put(modules, module, %{data | summary: disassemble(ref)}), count + 1}

      _cached ->
        {modules, count}
    end
  end

  defp disassemble(ref) do
    with {:ok, binary} <- beam_binary(ref),
         {:ok, _module, summary} <- Bytecode.summarize(binary) do
      summary
    else
      _ -> %{}
    end
  end

  defp functions(modules, picked) do
    for {module, true} <- picked,
        {mfa, function} <- modules[module].summary,
        into: %{},
        do: {mfa, function}
  end

  # Helpers as a fixed point: a function joins when one of its own arguments reaches the event
  # position of the hook or of a helper. `via` is what its fire sites show.
  defp grow(functions, helpers) do
    next =
      for {mfa, %{sites: sites}} <- functions,
          {kind, callee, args} <- sites,
          {position, via} <- Map.get(helpers, callee, %{}),
          {:param, own} <- Map.get(args, position, []),
          not Map.has_key?(Map.get(helpers, mfa, %{}), own),
          reduce: helpers do
        acc ->
          Map.update(
            acc,
            mfa,
            %{own => shown(kind, callee, via)},
            &Map.put_new(&1, own, shown(kind, callee, via))
          )
      end

    if next == helpers, do: helpers, else: grow(functions, next)
  end

  # A fire site shows the function it calls, unless that is a closure or another function the
  # compiler made, which shows what it calls in turn.
  defp shown(:call, callee, via), do: if(Bytecode.made?(callee), do: via, else: callee)
  defp shown(:fun, _lambda, via), do: via

  # The modules of zero-arity functions whose answer reaches an event position, when they are not
  # picked yet; name functions often live in a module that never imports the hook.
  defp name_modules(modules, picked, helpers) do
    functions = functions(modules, picked)

    for {_mfa, %{sites: sites}} <- functions,
        {_kind, callee, args} <- sites,
        {position, _via} <- Map.get(helpers, callee, %{}),
        {:result, name_function} <- Map.get(args, position, []),
        {module, _, _} <- unresolved(name_function, functions, %{}),
        Map.has_key?(modules, module),
        not Map.has_key?(picked, module),
        into: %{},
        do: {module, true}
  end

  defp unresolved(mfa, functions, seen) do
    cond do
      Map.has_key?(seen, mfa) ->
        []

      Map.has_key?(functions, mfa) ->
        for {:result, next} <- functions[mfa].returns,
            found <- unresolved(next, functions, Map.put(seen, mfa, true)),
            do: found

      true ->
        [mfa]
    end
  end

  defp fired(modules, picked, helpers) do
    functions = functions(modules, picked)
    referrers = referrers(functions)

    for {{module, _, _} = mfa, %{sites: sites}} <- functions,
        {kind, callee, args} <- sites,
        {position, via} <- Map.get(helpers, callee, %{}),
        token <- Map.get(args, position, []),
        event <- names(token, functions, %{}),
        function <- owners(mfa, referrers) do
      %{
        event: event,
        app: modules[module].app,
        module: module,
        function: function,
        via: shown(kind, callee, via)
      }
    end
  end

  defp names({:literal, event}, _functions, _seen), do: [event]

  defp names({:result, mfa}, functions, seen) do
    case functions do
      %{^mfa => %{returns: returns}} ->
        if Map.has_key?(seen, mfa),
          do: [],
          else: Enum.flat_map(returns, &names(&1, functions, Map.put(seen, mfa, true)))

      _ ->
        []
    end
  end

  defp names(_token, _functions, _seen), do: []

  # The functions of a module that create each compiler-made function as a closure or call it, as
  # the `else` of a `with` is called.
  defp referrers(functions) do
    for {mfa, %{refs: refs}} <- functions, made <- refs, reduce: %{} do
      acc -> Map.update(acc, made, [mfa], &[mfa | &1])
    end
  end

  # The functions a fire site belongs to: its own function, or for a compiler-made one, the nearest
  # real functions up the chain of referrers (a nested closure belongs to the top one). One that no
  # real function reaches stays as it is.
  defp owners(mfa, referrers) do
    case reach(mfa, referrers, %{}) do
      [] -> [mfa]
      found -> Enum.uniq(found)
    end
  end

  defp reach(mfa, referrers, seen) do
    case referrers do
      %{^mfa => parents} when not is_map_key(seen, mfa) ->
        Enum.flat_map(parents, &reach(&1, referrers, Map.put(seen, mfa, true)))

      %{^mfa => _parents} ->
        []

      _ ->
        if Bytecode.made?(mfa), do: [], else: [mfa]
    end
  end

  ####################################################################################
  ###################### (▰˘◡˘▰) Run-time names (▰˘◡˘▰) ########################
  ####################################################################################
  defp merge_runtime(found) do
    added = Hook.call(@runtime_event, [])

    runtime =
      for entry <- List.wrap(added), valid = runtime_entry(entry), valid != nil, do: valid

    found ++ runtime
  end

  defp runtime_entry(%{event: event, app: app} = entry) when is_binary(event) and is_atom(app),
    do: %{event: event, app: app, module: runtime_module(entry), function: nil, via: nil}

  defp runtime_entry(entry) do
    Logger.warning(
      "[mishka_installer.event] a #{@runtime_event} plugin gave #{inspect(entry)}; " <>
        "an entry is a map with an :event string and an :app atom"
    )

    nil
  end

  defp runtime_module(%{module: module}) when is_atom(module) and not is_nil(module), do: module
  defp runtime_module(_entry), do: nil

  defp entries(found) do
    found
    |> Enum.group_by(& &1.event)
    |> Enum.map(fn {event, rows} ->
      %{
        event: event,
        apps: collect(rows, :app),
        modules: collect(rows, :module),
        functions: collect(rows, :function),
        via: collect(rows, :via)
      }
    end)
    |> Enum.sort_by(& &1.event)
  end

  defp collect(rows, key),
    do:
      rows
      |> Enum.map(&Map.fetch!(&1, key))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

  ####################################################################################
  ########################### (▰˘◡˘▰) Sources (▰˘◡˘▰) ##########################
  ####################################################################################
  defp sources(opts) do
    cond do
      beams = Keyword.get(opts, :beams) -> beam_sources(beams)
      lib_dir = Keyword.get(opts, :lib_dir) -> build_sources(lib_dir)
      true -> loaded_sources()
    end
  end

  defp beam_sources(beams) do
    for {app, binary} <- beams, {:ok, {module, md5}} <- [:beam_lib.md5(binary)] do
      %{module: module, app: app, ref: binary, md5: md5}
    end
  end

  defp loaded_sources() do
    specs =
      for {app, _description, _version} <- Application.loaded_applications(), into: %{} do
        {app, Application.spec(app)}
      end

    for app <- dependents(specs),
        ebin = ebin(app),
        module <- Keyword.get(specs[app], :modules, []) do
      %{module: module, app: app, ref: {:module, module, ebin}, md5: loaded_md5(module)}
    end
  end

  defp build_sources(lib_dir) do
    specs =
      for app_dir <- File.ls!(lib_dir),
          file = Path.join([lib_dir, app_dir, "ebin", app_dir <> ".app"]),
          {:ok, [{:application, app, spec}]} <- [:file.consult(file)],
          into: %{},
          do: {app, Keyword.put(spec, :ebin, Path.join([lib_dir, app_dir, "ebin"]))}

    for app <- dependents(specs), module <- Keyword.get(specs[app], :modules, []) do
      path = Path.join(specs[app][:ebin], Atom.to_string(module) <> ".beam")
      %{module: module, app: app, ref: {:path, path}, md5: nil}
    end
  end

  # `:mishka_installer` and every app that depends on it, directly or through another app.
  defp dependents(specs) do
    deps =
      Map.new(specs, fn {app, spec} ->
        {app,
         Keyword.get(spec, :applications, []) ++ Keyword.get(spec, :included_applications, [])}
      end)

    apps = grow_apps(deps, %{mishka_installer: true})
    specs |> Map.keys() |> Enum.filter(&Map.has_key?(apps, &1)) |> Enum.sort()
  end

  defp grow_apps(deps, apps) do
    next =
      for {app, needs} <- deps,
          Enum.any?(needs, &Map.has_key?(apps, &1)),
          into: apps,
          do: {app, true}

    if map_size(next) == map_size(apps), do: apps, else: grow_apps(deps, next)
  end

  defp ebin(app) do
    case :code.lib_dir(app) do
      {:error, _} -> ""
      dir -> Path.join(List.to_string(dir), "ebin")
    end
  end

  defp loaded_md5(module) do
    if :erlang.module_loaded(module), do: module.module_info(:md5)
  end
end
