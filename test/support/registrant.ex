# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_installer/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaInstallerTest.Support.Registrant do
  @moduledoc """
  Registers a plugin from the node it is spawned on and tells the test, by message, when the
  registration has done its look and is about to write. A test that holds the table's write lock has
  two registrations past the look before either writes, whichever node they run on.
  """
  alias MishkaInstaller.Event.Event

  @write {:mnesia, :sync_transaction, 1}

  @doc """
  Sends `test` `{:about_to_write, node}` at the write, and `{:registered, node, answer}` after it.
  """
  @spec run(pid(), module(), String.t(), map()) :: term()
  def run(test, plugin, event, initial) do
    watcher = self()

    pid =
      spawn_link(fn ->
        receive do
          :go -> send(watcher, {:answer, Event.register(plugin, event, initial)})
        end
      end)

    :erlang.trace(pid, true, [:call])
    :erlang.trace_pattern(@write, true, [])
    send(pid, :go)

    receive do
      {:trace, ^pid, :call, {:mnesia, :sync_transaction, _args}} ->
        send(test, {:about_to_write, node()})
    end

    receive do
      {:answer, answer} -> send(test, {:registered, node(), answer})
    end
  end
end
