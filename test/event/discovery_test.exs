defmodule MishkaInstaller.Event.DiscoveryTest.Compile do
  @moduledoc false
  # Compiles source in memory and strips the debug info, as `mix release` does. Every module name
  # carries a fresh prefix, so a test (or a repeated run) never redefines another's module.

  def beams(app, source) do
    for {_module, binary} <- Code.compile_string(source) do
      {:ok, {_, stripped}} = :beam_lib.strip(binary)
      {app, stripped}
    end
  end

  def prefix(), do: "DiscoveryT#{System.unique_integer([:positive])}"
end

defmodule MishkaInstaller.Event.DiscoveryTest do
  use ExUnit.Case, async: true
  alias MishkaInstaller.Event.Discovery
  alias MishkaInstaller.Event.Discovery.Bytecode
  import MishkaInstaller.Event.DiscoveryTest.Compile

  @hook {MishkaInstaller.Event.Hook, :call, 2}

  defp scan(beams), do: Discovery.scan(beams: beams)

  defp entry(entries, event), do: Enum.find(entries, &(&1.event == event))

  test "a literal event is found with its app, module, function and the call that fires it" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Checkout do
          def pay(order), do: MishkaInstaller.Event.Hook.call("shop:order:paid", order)
        end
        """)
      )

    module = Module.concat(p, "Checkout")

    assert %{apps: [:shop], modules: [^module], functions: [{^module, :pay, 1}], via: [@hook]} =
             entry(entries, "shop:order:paid")
  end

  test "Hook.call! with and without options is found" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Strict do
          def a(x), do: MishkaInstaller.Event.Hook.call!("shop:strict:two", x)
          def b(x), do: MishkaInstaller.Event.Hook.call!("shop:strict:three", x, return: true)
          def c(x), do: MishkaInstaller.Event.Hook.call("shop:plain:three", x, private: %{a: 1})
        end
        """)
      )

    assert entry(entries, "shop:strict:two").via == [{MishkaInstaller.Event.Hook, :call!, 2}]
    assert entry(entries, "shop:strict:three").via == [{MishkaInstaller.Event.Hook, :call!, 3}]
    assert entry(entries, "shop:plain:three").via == [{MishkaInstaller.Event.Hook, :call, 3}]
  end

  test "a helper chain of 3 hops over 2 modules and 2 apps counts, whatever argument holds the name" do
    p = prefix()

    core =
      beams(:core, """
      defmodule #{p}.Plugins do
        def notify(event, payload), do: #{p}.Relay.relay(payload, event, :sync)
      end

      defmodule #{p}.Relay do
        def relay(payload, event, mode), do: deliver(mode, event, payload)
        defp deliver(_mode, event, payload), do: MishkaInstaller.Event.Hook.call(event, payload)
      end
      """)

    shop =
      beams(:shop, """
      defmodule #{p}.Orders do
        def placed(order), do: #{p}.Plugins.notify("shop:order:placed", order)
      end
      """)

    entries = scan(core ++ shop)
    orders = Module.concat(p, "Orders")
    plugins = Module.concat(p, "Plugins")

    assert %{apps: [:shop], modules: [^orders], via: [{^plugins, :notify, 2}]} =
             entry(entries, "shop:order:placed")
  end

  test "a helper that calls the hook inside a closure counts, and the closure belongs to its creator" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Async do
          def call(event, payload), do: Task.start(fn -> MishkaInstaller.Event.Hook.call(event, payload) end)
        end

        defmodule #{p}.Fire do
          def later(x), do: #{p}.Async.call("shop:later", x)
          def each(list), do: Enum.each(list, fn x -> MishkaInstaller.Event.Hook.call("shop:each", x) end)
        end
        """)
      )

    fire = Module.concat(p, "Fire")
    async = Module.concat(p, "Async")

    assert %{via: [{^async, :call, 2}], functions: [{^fire, :later, 1}]} =
             entry(entries, "shop:later")

    assert %{via: [@hook], functions: [{^fire, :each, 1}]} = entry(entries, "shop:each")
  end

  test "a name function stands for its literal, through another name function too" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Events do
          def order_paid, do: "shop:order:paid_by_name"
          def paid_alias, do: order_paid()
        end

        defmodule #{p}.Pay do
          def run(x), do: MishkaInstaller.Event.Hook.call(#{p}.Events.order_paid(), x)
          def again(x), do: MishkaInstaller.Event.Hook.call(#{p}.Events.paid_alias(), x)
        end
        """)
      )

    pay = Module.concat(p, "Pay")

    assert %{functions: [{^pay, :again, 1}, {^pay, :run, 1}]} =
             entry(entries, "shop:order:paid_by_name")
  end

  test "a name saved in a stack register across another call is found" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Events do
          def saved, do: "shop:saved:across"
        end

        defmodule #{p}.Save do
          def run(x) do
            event = #{p}.Events.saved()
            payload = Map.new(x)
            other = Enum.count(payload)
            MishkaInstaller.Event.Hook.call(event, {payload, other})
          end
        end
        """)
      )

    assert entry(entries, "shop:saved:across")
  end

  test "names picked by a case between literals are all found" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Pick do
          def run(status, x) do
            event = case status do
              :ok -> "shop:pick:ok"
              :error -> "shop:pick:error"
              _ -> "shop:pick:other"
            end

            MishkaInstaller.Event.Hook.call(event, x)
          end
        end
        """)
      )

    for event <- ~w(shop:pick:ok shop:pick:error shop:pick:other),
        do: assert(entry(entries, event))
  end

  test "an interpolated, overwritten or run-time name is not found, and the scan does not crash" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Dynamic do
          def interpolated(app, x), do: MishkaInstaller.Event.Hook.call("\#{app}:after_create", x)

          def overwritten(x) do
            event = String.upcase("shop:stale")
            MishkaInstaller.Event.Hook.call(event, x)
          end

          def from_map(names, x), do: MishkaInstaller.Event.Hook.call(names["key"], x)
          def from_tuple({event, x}), do: MishkaInstaller.Event.Hook.call(event, x)
          def applied(rest), do: apply(MishkaInstaller.Event.Hook, :call, ["shop:applied" | rest])
          def payload(x), do: MishkaInstaller.Event.Hook.call(x, "shop:not_an_event")
        end
        """)
      )

    assert entries |> Enum.map(& &1.event) |> Enum.filter(&String.starts_with?(&1, "shop:")) == []
  end

  test "an atom, a number or a list in the event position is not an event" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Odd do
          def a(x), do: MishkaInstaller.Event.Hook.call(:shop_atom, x)
          def b(x), do: MishkaInstaller.Event.Hook.call(["shop:list"], x)
        end
        """)
      )

    assert entries |> Enum.map(& &1.event) |> Enum.filter(&String.starts_with?(&1, "shop:")) == []
  end

  test "a beam that is not one is skipped" do
    assert Discovery.scan(beams: [{:shop, "not a beam"}]) |> Enum.all?(&is_binary(&1.event))
  end

  test "every instruction of the installer and of Elixir's own modules is modelled" do
    {:ok, modules} = :application.get_key(:mishka_installer, :modules)
    stdlib = [Enum, String, Kernel, Map, Keyword, Task, GenServer, Code, Stream, Path, File, URI]
    erlang = [:lists, :maps, :gen_server, :beam_lib, :binary, :unicode, :ets]

    unmodelled =
      for module <- modules ++ stdlib ++ erlang,
          {:beam_file, _, _, _, _, functions} <- [:beam_disasm.file(:code.which(module))],
          {:function, _, _, _, code} <- functions,
          instruction <- code,
          not Bytecode.modeled?(instruction),
          uniq: true,
          do: instruction

    assert unmodelled == []
  end

  test "an event fired from the else of a with belongs to its function, and shows the wrapper as via" do
    p = prefix()

    entries =
      scan(
        beams(:shop, """
        defmodule #{p}.Names do
          def later, do: "shop:with:later"
        end

        defmodule #{p}.Relay do
          def notify(event, payload), do: MishkaInstaller.Event.Hook.call(event, payload)
        end

        defmodule #{p}.Flow do
          def literal(x) do
            with {:ok, y} <- Map.fetch(x, :k) do
              #{p}.Relay.notify("shop:with:ok", y)
            else
              _ -> #{p}.Relay.notify("shop:with:else", x)
            end
          end

          def bound(x) do
            event = #{p}.Names.later()

            with {:ok, y} <- Map.fetch(x, :k) do
              y
            else
              _ -> #{p}.Relay.notify(event, x)
            end
          end
        end
        """)
      )

    flow = Module.concat(p, "Flow")
    via = [{Module.concat(p, "Relay"), :notify, 2}]

    assert %{functions: [{^flow, :literal, 1}], via: ^via} = entry(entries, "shop:with:else")
    assert %{functions: [{^flow, :bound, 1}], via: ^via} = entry(entries, "shop:with:later")
  end

  test "generated names and wrapper chains are all found" do
    for _case <- 1..20 do
      {beams, expected} = generated_case()
      entries = scan(beams)

      for {event, via} <- expected do
        assert %{via: found_via} = entry(entries, event), "#{event} was not found"
        assert via in found_via
      end
    end
  end

  # A chain of 0 to 3 wrappers, each taking the name at a random argument position, and a caller
  # firing 1 to 4 random names through it.
  defp generated_case() do
    p = prefix()
    depth = :rand.uniform(4) - 1

    {wrappers, top} =
      Enum.reduce(1..depth//1, {[], {"MishkaInstaller.Event.Hook.call", 0, 2}}, fn n,
                                                                                   {acc, inner} ->
        arity = :rand.uniform(3) + 1
        position = :rand.uniform(arity) - 1
        {inner_fun, inner_position, inner_arity} = inner
        other = rem(position + 1, arity)
        used = [position, other]
        args = Enum.map(0..(arity - 1), &if(&1 in used, do: "a#{&1}", else: "_a#{&1}"))

        inner_args =
          Enum.map(0..(inner_arity - 1), fn
            ^inner_position -> "a#{position}"
            _ -> "a#{other}"
          end)

        source = """
        defmodule #{p}.W#{n} do
          def wrap(#{Enum.join(args, ", ")}), do: #{inner_fun}(#{Enum.join(inner_args, ", ")})
        end
        """

        {[source | acc], {"#{p}.W#{n}.wrap", position, arity}}
      end)

    {top_fun, top_position, top_arity} = top
    events = for _ <- 1..:rand.uniform(4), do: random_name()

    calls =
      events
      |> Enum.with_index()
      |> Enum.map(fn {event, index} ->
        args =
          Enum.map(0..(top_arity - 1), fn
            ^top_position -> inspect(event)
            _ -> "x"
          end)

        "  def f#{index}(x), do: #{top_fun}(#{Enum.join(args, ", ")})"
      end)

    caller = "defmodule #{p}.Caller do\n#{Enum.join(calls, "\n")}\nend\n"
    beams = beams(:generated, Enum.join(Enum.reverse(wrappers), "\n") <> caller)

    via =
      if depth == 0,
        do: @hook,
        else: {Module.concat([p, "W#{depth}"]), :wrap, top_arity}

    {beams, Enum.map(events, &{&1, via})}
  end

  defp random_name() do
    alphabet = ~c"abcdefghijklmnopqrstuvwxyz_:0123456789"
    body = for _ <- 1..(:rand.uniform(30) + 2), into: "", do: <<Enum.random(alphabet)>>
    "gen:" <> body
  end
end

defmodule MishkaInstaller.Event.DiscoveryServerTest.RuntimeNames do
  @moduledoc false
  def call(entries) do
    added = [
      %{event: "runtime:post:after_create", app: :runtime_app, module: __MODULE__},
      %{event: "runtime:post:after_update", app: :runtime_app},
      "not an entry"
    ]

    {:reply, entries ++ added}
  end
end

defmodule MishkaInstaller.Event.DiscoveryServerTest do
  use ExUnit.Case, async: false
  alias MishkaInstaller.Event.{Discovery, Event, ModuleStateCompiler}
  alias MishkaInstaller.Event.DiscoveryServerTest.RuntimeNames
  import MishkaInstaller.Event.DiscoveryTest.Compile

  @stop [:mishka_installer, :event, :discovery, :stop]
  @start [:mishka_installer, :event, :discovery, :start]
  @runtime_event "mishka_installer:event:discovery"

  setup do
    lib_dir =
      Path.join(System.tmp_dir!(), "mishka-discovery-#{System.unique_integer([:positive])}")

    ebin = Path.join([lib_dir, "demo_app", "ebin"])
    File.mkdir_p!(ebin)
    p = prefix()

    write_beams!(ebin, """
    defmodule #{p}.Names do
      def renamed, do: "demo:by_name"
    end

    defmodule #{p}.Plain do
      def nothing(x), do: {:plain, x, "demo:never"}
    end
    """)

    write_beams!(ebin, fire_source(p, "demo:first"))

    modules = ebin |> File.ls!() |> Enum.map(&(&1 |> Path.rootname() |> String.to_atom()))

    app =
      {:application, :demo_app,
       [applications: [:kernel, :stdlib, :mishka_installer], modules: modules]}

    File.write!(Path.join(ebin, "demo_app.app"), :io_lib.format(~c"~p.~n", [app]))

    ref = :telemetry_test.attach_event_handlers(self(), [@start, @stop])

    on_exit(fn ->
      :telemetry.detach(ref)
      :persistent_term.erase({Discovery, :index})
      File.rm_rf!(lib_dir)
    end)

    %{lib_dir: lib_dir, ebin: ebin, prefix: p}
  end

  defp fire_source(p, event) do
    """
    defmodule #{p}.Fire do
      def run(x), do: MishkaInstaller.Event.Hook.call(#{inspect(event)}, x)
      def named(x), do: MishkaInstaller.Event.Hook.call(#{p}.Names.renamed(), x)
    end
    """
  end

  defp write_beams!(ebin, source) do
    for {_app, binary} <- beams(:demo_app, source) do
      {:ok, {module, _}} = :beam_lib.md5(binary)
      File.write!(Path.join(ebin, "#{module}.beam"), binary)
    end
  end

  defp start!(lib_dir) do
    start_supervised!({Discovery, lib_dir: lib_dir})
    assert_receive {@stop, _ref, stop, %{trigger: :boot}}
    stop
  end

  test "the boot scan runs in its own process, reads only importing modules and emits start and stop",
       %{lib_dir: lib_dir} do
    stop = start!(lib_dir)

    assert_received {@start, _ref, %{system_time: _}, %{trigger: :boot}}
    assert %{modules: 3, disassembled: 2, cached: 0, events: 2, duration: _} = stop
    assert {:ok, %{apps: [:demo_app]}} = Discovery.fetch("demo:first")
    assert {:ok, _} = Discovery.fetch("demo:by_name")
    assert Discovery.fetch("demo:never") == :error
    assert Enum.map(Discovery.by_app(:demo_app), & &1.event) == ["demo:by_name", "demo:first"]
    assert Discovery.by_app(:other_app) == []
  end

  test "an unchanged module is not read again, and a changed one is",
       %{lib_dir: lib_dir, ebin: ebin, prefix: p} do
    start!(lib_dir)

    assert :ok = Discovery.refresh()
    assert_received {@stop, _ref, %{disassembled: 0, cached: 3}, %{trigger: :refresh}}

    fire = Module.concat(p, "Fire")
    :code.purge(fire)
    :code.delete(fire)
    write_beams!(ebin, fire_source(p, "demo:second"))
    assert :ok = Discovery.refresh()
    assert_received {@stop, _ref, %{disassembled: 1, cached: 2}, %{trigger: :refresh}}

    assert {:ok, _} = Discovery.fetch("demo:second")
    assert Discovery.fetch("demo:first") == :error
  end

  test "reading sends no message and does not wait on the Discovery process", %{lib_dir: lib_dir} do
    start!(lib_dir)
    :sys.suspend(Discovery)
    :erlang.trace(self(), true, [:send])

    assert [_, _] = Discovery.events()
    assert {:ok, _} = Discovery.fetch("demo:first")
    assert [_, _] = Discovery.by_app(:demo_app)

    :erlang.trace(self(), false, [:send])
    :sys.resume(Discovery)
    refute_received {:trace, _, :send, _, _}
  end

  test "an install or uninstall scans again", %{lib_dir: lib_dir} do
    start!(lib_dir)

    MishkaInstaller.broadcast("installer", :install, %{app: "demo_app"})
    assert_receive {@stop, _ref, _, %{trigger: :install}}

    MishkaInstaller.broadcast("installer", :uninstall, %{app: "demo_app"})
    assert_receive {@stop, _ref, _, %{trigger: :uninstall}}
  end

  @tag :capture_log
  test "names a plugin gives at run time are merged in, and a bad entry is skipped",
       %{lib_dir: lib_dir} do
    start!(lib_dir)

    {:ok, plugin} =
      Event.builder(%{name: RuntimeNames, event: @runtime_event, extension: :mishka_installer})

    :ok = ModuleStateCompiler.create([plugin], @runtime_event)
    on_exit(fn -> ModuleStateCompiler.purge(@runtime_event) end)

    MishkaInstaller.broadcast("event", :purge_create, @runtime_event)
    assert_receive {@stop, _ref, _, %{trigger: :runtime}}

    assert {:ok, %{apps: [:runtime_app], modules: [RuntimeNames], via: [], functions: []}} =
             Discovery.fetch("runtime:post:after_create")

    assert {:ok, %{modules: []}} = Discovery.fetch("runtime:post:after_update")
    assert {:ok, _} = Discovery.fetch("demo:first")
    refute Enum.any?(Discovery.events(), &(&1.event == "not an entry"))
  end
end
