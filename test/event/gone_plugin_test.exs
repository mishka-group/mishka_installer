# Plugins this suite registers. `Removed` is never defined: it stands for a plugin a newer version of
# its extension no longer has.
defmodule MishkaInstallerTest.Event.GonePluginTest.Kept do
  @moduledoc false
  def config(:app), do: :mishka_installer
  def call(state), do: {:reply, Map.update(state, :ran, [__MODULE__], &(&1 ++ [__MODULE__]))}
end

defmodule MishkaInstallerTest.Event.GonePluginTest.Dependent do
  @moduledoc false
  def config(:app), do: :mishka_installer
  def call(state), do: {:reply, Map.update(state, :ran, [__MODULE__], &(&1 ++ [__MODULE__]))}
end

defmodule MishkaInstallerTest.Event.GonePluginTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias MishkaInstaller.Event.{Event, EventHandler, Hook, ModuleStateCompiler}
  alias MishkaInstallerTest.Event.GonePluginTest.{Dependent, Kept}
  alias MishkaInstallerTest.Support.ProcessHelpers

  @removed MishkaInstallerTest.Event.GonePluginTest.Removed
  @event "gone_plugin_evt"
  @dependent_event "gone_plugin_dependent_evt"

  setup do
    :persistent_term.put(:compile_status, "ready")
    tmp = Path.join(System.tmp_dir!(), "mishka-gone-#{System.unique_integer([:positive])}")

    Application.put_env(:mishka_installer, MishkaInstaller.MnesiaRepo,
      mnesia_dir: tmp,
      essential: [Event]
    )

    on_exit(fn ->
      for name <- [MishkaInstaller.MnesiaRepo, EventHandler] do
        pid = Process.whereis(name)

        if is_pid(pid) and Process.alive?(pid),
          do: ProcessHelpers.stop_if_running(name)
      end

      for event <- [@event, @dependent_event], do: ModuleStateCompiler.purge(event)
      File.rm_rf!(tmp)
    end)

    MishkaInstaller.subscribe("mnesia")
    start_supervised!(EventHandler)
    start_supervised!(MishkaInstaller.MnesiaRepo)
    assert_receive %{status: :synchronized, channel: "mnesia"}

    # The handler's own boot sync — `unregister_gone/1`, then the events — is over before a test
    # writes anything it could take.
    assert_receive %{status: :event_status, channel: "mnesia", data: "ready"}

    :ok
  end

  # A started plugin of `@event` whose module its extension no longer has, one that is still there
  # beside it, and a plugin of another event that depends on the gone one.
  defp left_behind do
    {:ok, _} =
      Event.write(%{
        name: @removed,
        event: @event,
        extension: :mishka_installer,
        status: :started
      })

    {:ok, _} = Event.register(Kept, @event, %{depends: []})
    {:ok, _} = Event.start(:name, Kept, false)

    {:ok, _} =
      Event.write(%{
        name: Dependent,
        event: @dependent_event,
        extension: :mishka_installer,
        status: :started,
        depends: [@removed]
      })

    :ok = EventHandler.do_compile(@event, :start, false)
  end

  defp from_another_node(name) do
    {:ok, _} =
      Event.write(%{
        name: name,
        event: @event,
        extension: :mishka_installer,
        status: :started,
        extra: [%{ephemeral: true}]
      })
  end

  describe "gone?/1" do
    test "is true only when the extension is loaded and holds no such module" do
      assert Event.gone?(%{name: @removed, extension: :mishka_installer})

      refute Event.gone?(%{name: Event, extension: :mishka_installer})
      refute Event.gone?(%{name: Kept, extension: :mishka_installer})
      refute Event.gone?(%{name: @removed, extension: :an_extension_not_loaded_yet})
      refute Event.gone?(%{name: "not a module", extension: :mishka_installer})
    end
  end

  describe "unregister_gone/1" do
    test "unregisters a gone plugin, holds what depended on it, and its event runs the rest" do
      left_behind()

      assert Hook.call(@event, %{}, cannot_run: :cannot_run) == :cannot_run

      assert [%{name: @removed}] = Event.unregister_gone(false)

      assert is_nil(Event.get(:name, @removed))
      assert Event.get(:name, Kept).status == :started
      assert Event.get(:name, Dependent).status == :held
      assert Hook.call(@event, %{}) == %{ran: [Kept]}
    end

    test "leaves a plugin whose extension is not loaded, and its event still cannot run" do
      {:ok, _} =
        Event.write(%{
          name: @removed,
          event: @event,
          extension: :an_extension_not_loaded_yet,
          status: :started
        })

      log = capture_log(fn -> :ok = EventHandler.do_compile(@event, :start, false) end)
      assert log =~ "#{inspect(@event)} cannot run: [#{inspect(@removed)}] not loaded"

      assert Event.unregister_gone(false) == []
      assert %Event{name: @removed} = Event.get(:name, @removed)
      assert Hook.call(@event, %{}) == %{}
      assert Hook.call(@event, %{}, cannot_run: :cannot_run) == :cannot_run
    end
  end

  describe "an ephemeral plugin" do
    test "is registered with its mark in extra, which a second register keeps once" do
      {:ok, plugin} = Event.register(Kept, @event, %{ephemeral: true, extra: [%{note: "a"}]})
      assert Event.ephemeral?(plugin)
      assert plugin.extra == [%{ephemeral: true}, %{note: "a"}]

      {:ok, again} = Event.register(Kept, @event, %{ephemeral: true, extra: plugin.extra})
      assert again.extra == [%{ephemeral: true}, %{note: "a"}]

      {:ok, kept} = Event.register(Dependent, @dependent_event, %{})
      refute Event.ephemeral?(kept)
    end

    test "whose node is gone is dropped on boot with a debug line, not a warning" do
      {:ok, _} =
        Event.write(%{
          name: @removed,
          event: @event,
          extension: :mishka_installer,
          status: :started,
          extra: [%{ephemeral: true}]
        })

      test_pid = self()
      handler = {__MODULE__, make_ref()}

      :telemetry.attach(
        handler,
        [:mishka_installer, :event, :unregistered_gone],
        fn _event, _measurements, metadata, _ -> send(test_pid, {:gone, metadata}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)

      log =
        capture_log([level: :warning], fn ->
          send(Process.whereis(EventHandler), %{status: :compile_synchronized, channel: "mnesia"})
          assert_receive {:gone, %{plugin: @removed, ephemeral: true}}
        end)

      refute log =~ "no longer has this module"
      assert is_nil(Event.get(:name, @removed))
    end
  end

  describe "an ephemeral plugin whose module is not on this node" do
    setup do
      on_exit(fn ->
        :code.purge(@removed)
        :code.delete(@removed)
      end)

      {:ok, _} = Event.register(Kept, @event, %{})
      {:ok, _} = Event.start(:name, Kept, false)
      :ok
    end

    test "is left out of the chain, and the others run" do
      from_another_node(@removed)

      log = capture_log(fn -> :ok = EventHandler.do_compile(@event, :start, false) end)

      refute log =~ "cannot run"
      assert Hook.call(@event, %{}, cannot_run: :refused) == %{ran: [Kept]}
    end

    test "runs once this node makes the module and registers it" do
      from_another_node(@removed)
      :ok = EventHandler.do_compile(@event, :start, false)
      assert Hook.call(@event, %{}, cannot_run: :refused) == %{ran: [Kept]}

      Module.create(
        @removed,
        quote do
          def config(:app), do: :mishka_installer
          def call(state), do: {:reply, Map.update!(state, :ran, &(&1 ++ [__MODULE__]))}
        end,
        Macro.Env.location(__ENV__)
      )

      MishkaInstaller.subscribe("event")
      {:ok, %{status: :started}} = Event.register(@removed, @event, %{ephemeral: true})
      assert_receive %{status: :purge_create, channel: "event", data: @event}

      assert Hook.call(@event, %{}, cannot_run: :refused) == %{ran: [Kept, @removed]}
    end

    test "does not hide a missing plugin that is not ephemeral" do
      from_another_node(@removed)
      missing = Module.concat(@removed, "AndNotEphemeral")

      {:ok, _} =
        Event.write(%{
          name: missing,
          event: @event,
          extension: :mishka_installer,
          status: :started
        })

      log = capture_log(fn -> :ok = EventHandler.do_compile(@event, :start, false) end)

      assert log =~ "#{inspect(@event)} cannot run: [#{inspect(missing)}] not loaded"
      assert Hook.call(@event, %{}, cannot_run: :refused) == :refused
    end

    test "still stops the event when another of its plugins depends on it" do
      from_another_node(@removed)
      {:ok, _} = Event.register(Dependent, @event, %{depends: [@removed]})

      capture_log(fn -> :ok = EventHandler.do_compile(@event, :start, false) end)
      {:ok, _} = Event.start(:name, Dependent, false)

      assert Hook.call(@event, %{}, cannot_run: :refused) == :refused
    end
  end

  describe "a plugin the table holds twice" do
    test "is one record after its next registration, and runs once for each call" do
      for _twice <- 1..2 do
        {:ok, _} =
          Event.write(%{
            name: Kept,
            event: @event,
            extension: :mishka_installer,
            status: :started
          })
      end

      :ok = EventHandler.do_compile(@event, :start, false)
      assert Hook.call(@event, %{}) == %{ran: [Kept, Kept]}
      %{id: id} = Event.get(:name, Kept)

      MishkaInstaller.subscribe("event")
      assert {:ok, %{id: ^id, status: :started}} = Event.register(Kept, @event, %{})
      assert_receive %{status: :purge_create, channel: "event", data: @event}

      assert [%{id: ^id}] = Event.get(:event, @event)
      assert Hook.call(@event, %{}) == %{ran: [Kept]}
    end
  end

  describe "on boot" do
    test "a gone plugin is unregistered before the events start, with a warning and telemetry" do
      left_behind()
      test_pid = self()
      handler = {__MODULE__, make_ref()}

      :telemetry.attach_many(
        handler,
        [[:mishka_installer, :event, :unregistered_gone], [:mishka_installer, :event, :compile]],
        fn [_, _, name], _measurements, metadata, _ -> send(test_pid, {name, metadata}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)

      log =
        capture_log(fn ->
          send(Process.whereis(EventHandler), %{status: :compile_synchronized, channel: "mnesia"})

          assert_receive {:unregistered_gone,
                          %{
                            plugin: @removed,
                            event: @event,
                            extension: :mishka_installer,
                            ephemeral: false
                          }}

          assert_receive {:compile, %{event: @event, result: :ok}}
        end)

      assert log =~ "unregistered #{inspect(@removed)}"
      assert log =~ ":mishka_installer no longer has this module"
      assert is_nil(Event.get(:name, @removed))
      assert Hook.call(@event, %{}) == %{ran: [Kept]}
    end
  end
end
