defmodule MishkaInstaller.Event.Discovery.Bytecode do
  @moduledoc false
  # Reads one compiled module with `:beam_disasm` and sums up, for each function, what may sit in the
  # argument registers at each call and what a zero-arity function answers.
  #
  # The walk follows the function's control flow: each label's register state is the union of the
  # states of every jump and fall-through that reaches it, repeated until nothing grows. A register
  # holds a set of tokens, each a value that may be in it on some path:
  #
  #   * `{:literal, binary}` a string literal
  #   * `{:param, index}` the function's own argument `index` (`x<index>` on entry)
  #   * `{:result, mfa}` the answer of a call to a zero-arity function
  #
  # Every instruction that writes a register replaces or drops what was in it, so a value never
  # outlives the register that held it.
  #
  # Each function also lists `refs`, the compiler-made functions of its module it creates as a
  # closure (`make_fun2`, `make_fun3`) or calls locally (the `else` of a `with` is one), so a fire
  # site inside one can be traced back to the function it is written in.

  @type token :: {:literal, binary()} | {:param, non_neg_integer()} | {:result, mfa()}
  @type args :: %{non_neg_integer() => MapSet.t(token())}
  @type site :: {:call | :fun, mfa(), args()}
  @type function_summary :: %{sites: [site()], returns: MapSet.t(token()), refs: [mfa()]}
  @type summary :: %{mfa() => function_summary()}

  @calls [:call, :call_only, :call_last, :call_ext, :call_ext_only, :call_ext_last]
  @tail_calls [:call_only, :call_last, :call_ext_only, :call_ext_last]
  @local_calls [:call, :call_only, :call_last]
  @dynamic_calls [:call_fun, :call_fun2, :apply, :bs_init_writable]
  @frames [:allocate, :allocate_zero, :allocate_heap, :allocate_heap_zero, :deallocate]
  @no_write [
    :label,
    :line,
    :executable_line,
    :debug_line,
    :test_heap,
    :func_info,
    :int_code_end,
    :on_load,
    :nif_start,
    :remove_message,
    :timeout,
    :recv_marker_bind,
    :recv_marker_clear,
    :recv_marker_use,
    :bs_set_position,
    :set_tuple_element,
    :badmatch,
    :badrecord,
    :case_end,
    :if_end,
    :try_case_end,
    :jump,
    :select_val,
    :select_tuple_arity,
    :wait,
    :wait_timeout,
    :loop_rec_end,
    :return,
    :fclearerror,
    :fcheckerror
  ]
  @ends [
    :return,
    :jump,
    :select_val,
    :select_tuple_arity,
    :wait,
    :loop_rec_end,
    :badmatch,
    :badrecord,
    :case_end,
    :if_end,
    :try_case_end,
    :func_info,
    :int_code_end,
    :apply_last
  ]
  @pure_tests [
    :has_map_fields,
    :test_arity,
    :is_tagged_tuple,
    :is_record,
    :bs_match_string,
    :bs_skip_bits2,
    :bs_skip_utf8,
    :bs_skip_utf16,
    :bs_skip_utf32,
    :bs_test_tail2,
    :bs_test_unit
  ]
  @list_dst_tests [:bs_get_utf8, :bs_get_utf16, :bs_get_utf32]

  @doc false
  @spec summarize(binary() | charlist()) :: {:ok, module(), summary()} | :error
  def summarize(beam) do
    case :beam_disasm.file(beam) do
      {:beam_file, module, _exports, _attributes, _compile_info, functions} ->
        summary =
          for {:function, name, arity, entry, code} <- functions,
              function = walk_function(code, arity, entry),
              function.sites != [] or MapSet.size(function.returns) > 0 or function.refs != [],
              into: %{},
              do: {{module, name, arity}, function}

        {:ok, module, summary}

      _error ->
        :error
    end
  end

  @doc false
  @spec modeled?(term()) :: boolean()
  def modeled?(instruction), do: writes(instruction) != :unknown

  @doc false
  @spec made?(mfa()) :: boolean()
  def made?({_module, name, _arity}), do: made_name?(Atom.to_string(name))

  # The compiler names what it makes from a function's body with a leading dash, such as
  # `-run/1-fun-0-`, a name no `def` can take without `unquote`.
  defp made_name?("-" <> _rest), do: true
  defp made_name?(_name), do: false

  ####################################################################################
  ######################## (▰˘◡˘▰) Control flow (▰˘◡˘▰) ########################
  ####################################################################################
  defp walk_function(code, arity, entry) do
    indexed = List.to_tuple(code)
    labels = label_positions(indexed)
    params = Map.new(0..(arity - 1)//1, &{{:x, &1}, MapSet.new([{:param, &1}])})
    acc = %{sites: %{}, returns: MapSet.new()}
    acc = flow(indexed, labels, [entry], %{entry => params}, acc)

    returns = if arity == 0, do: acc.returns, else: MapSet.new()
    %{sites: Map.values(acc.sites), returns: returns, refs: refs(code)}
  end

  defp refs(code) do
    for instruction <- code,
        callee <- referenced(instruction),
        made?(callee),
        uniq: true,
        do: callee
  end

  defp referenced({op, _arity, {_, _, _} = callee}) when op in @local_calls, do: [callee]

  defp referenced({op, _arity, {_, _, _} = callee, _dealloc}) when op in @local_calls,
    do: [callee]

  defp referenced({:make_fun3, lambda, _index, _uniq, _dst, _env}), do: [lambda]
  defp referenced({:make_fun2, lambda, _index, _uniq, _free}), do: [lambda]
  defp referenced(_instruction), do: []

  defp label_positions(code) do
    for index <- 0..(tuple_size(code) - 1)//1,
        {:label, label} <- [elem(code, index)],
        into: %{},
        do: {label, index}
  end

  defp flow(_code, _labels, [], _states, acc), do: acc

  defp flow(code, labels, [label | queue], states, acc) do
    {queue, states, acc} =
      case labels do
        %{^label => index} -> walk(code, index + 1, Map.fetch!(states, label), queue, states, acc)
        _ -> {queue, states, acc}
      end

    flow(code, labels, queue, states, acc)
  end

  defp walk(code, index, _regs, queue, states, acc) when index >= tuple_size(code),
    do: {queue, states, acc}

  defp walk(code, index, regs, queue, states, acc) do
    case elem(code, index) do
      {:label, label} ->
        {queue, states} = enter(label, regs, queue, states)
        {queue, states, acc}

      instruction ->
        acc = record(instruction, regs, index, acc)

        {queue, states} =
          instruction
          |> targets([])
          |> Enum.reduce({queue, states}, fn label, {q, s} -> enter(label, regs, q, s) end)

        if ends?(instruction),
          do: {queue, states, acc},
          else: walk(code, index + 1, apply_writes(instruction, regs), queue, states, acc)
    end
  end

  defp enter(label, regs, queue, states) do
    case states do
      %{^label => old} ->
        new = join(old, regs)
        if new == old, do: {queue, states}, else: {[label | queue], Map.put(states, label, new)}

      _ ->
        {[label | queue], Map.put(states, label, regs)}
    end
  end

  defp join(left, right), do: Map.merge(left, right, fn _reg, a, b -> MapSet.union(a, b) end)

  defp targets({:literal, _}, acc), do: acc
  defp targets({:f, label}, acc) when is_integer(label) and label > 0, do: [label | acc]
  defp targets(list, acc) when is_list(list), do: Enum.reduce(list, acc, &targets/2)

  defp targets(tuple, acc) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.reduce(acc, &targets/2)

  defp targets(_other, acc), do: acc

  defp ends?(instruction) when is_atom(instruction), do: instruction in @ends
  defp ends?({op, _, _}) when op in @tail_calls, do: true
  defp ends?({op, _, _, _}) when op in @tail_calls, do: true
  defp ends?({:raise, _, _}), do: true
  defp ends?(instruction), do: elem(instruction, 0) in @ends

  ####################################################################################
  ########################## (▰˘◡˘▰) Sites (▰˘◡˘▰) #############################
  ####################################################################################
  defp record(:return, regs, _index, acc),
    do: %{acc | returns: MapSet.union(acc.returns, read(regs, {:x, 0}))}

  defp record({op, arity, callee}, regs, index, acc) when op in @calls,
    do: call_site(op, arity, mfa(callee), regs, index, acc)

  defp record({op, arity, callee, _deallocate}, regs, index, acc) when op in @calls,
    do: call_site(op, arity, mfa(callee), regs, index, acc)

  defp record(
         {:make_fun3, {_, _, total} = lambda, _index, _uniq, _dst, {:list, env}},
         regs,
         i,
         acc
       ),
       do: fun_site(lambda, total, env, regs, i, acc)

  defp record({:make_fun2, {_, _, total} = lambda, _index, _uniq, free}, regs, i, acc),
    do: fun_site(lambda, total, Enum.map(0..(free - 1)//1, &{:x, &1}), regs, i, acc)

  defp record(_instruction, _regs, _index, acc), do: acc

  defp call_site(op, arity, callee, regs, index, acc) do
    acc =
      if op in @tail_calls and arity == 0,
        do: %{acc | returns: MapSet.put(acc.returns, {:result, callee})},
        else: acc

    args =
      for p <- 0..(arity - 1)//1,
          set = read(regs, {:x, p}),
          MapSet.size(set) > 0,
          into: %{},
          do: {p, set}

    put_site(acc, index, {:call, callee, args})
  end

  defp fun_site(lambda, total, env, regs, index, acc) do
    base = total - length(env)

    args =
      for {reg, k} <- Enum.with_index(env),
          set = read(regs, reg),
          MapSet.size(set) > 0,
          into: %{},
          do: {base + k, set}

    put_site(acc, index, {:fun, lambda, args})
  end

  defp put_site(acc, _index, {:call, _callee, args}) when map_size(args) == 0, do: acc

  defp put_site(acc, index, {kind, callee, args} = site) do
    sites =
      Map.update(acc.sites, index, site, fn {_, _, old} ->
        {kind, callee, Map.merge(old, args, fn _p, a, b -> MapSet.union(a, b) end)}
      end)

    %{acc | sites: sites}
  end

  defp mfa({:extfunc, module, name, arity}), do: {module, name, arity}
  defp mfa({_module, _name, _arity} = mfa), do: mfa

  ####################################################################################
  ######################### (▰˘◡˘▰) Registers (▰˘◡˘▰) ##########################
  ####################################################################################
  defp apply_writes({:move, src, dst}, regs), do: put(regs, dst, value(regs, src))

  defp apply_writes({:swap, left, right}, regs) do
    left_value = read(regs, left)

    regs
    |> put(left, read(regs, right))
    |> put(right, left_value)
  end

  defp apply_writes({:trim, n, _remaining}, regs) do
    for {reg, set} <- regs, kept = trimmed(reg, n), kept != nil, into: %{}, do: {kept, set}
  end

  defp apply_writes({op, arity, callee}, regs) when op in [:call, :call_ext],
    do: after_call(regs, arity, mfa(callee))

  defp apply_writes({:make_fun3, _lambda, _index, _uniq, dst, _env}, regs), do: drop(regs, [dst])

  defp apply_writes(instruction, regs) do
    case writes(instruction) do
      :frame -> Map.reject(regs, &match?({{:y, _}, _}, &1))
      :all_x -> Map.reject(regs, &match?({{:x, _}, _}, &1))
      {:all_x, extra} -> regs |> Map.reject(&match?({{:x, _}, _}, &1)) |> drop(extra)
      :unknown -> drop(regs, registers(instruction, []))
      dsts -> drop(regs, dsts)
    end
  end

  defp after_call(regs, 0, callee) do
    regs
    |> Map.reject(&match?({{:x, _}, _}, &1))
    |> Map.put({:x, 0}, MapSet.new([{:result, callee}]))
  end

  defp after_call(regs, _arity, _callee), do: Map.reject(regs, &match?({{:x, _}, _}, &1))

  # The registers an instruction writes: a list, `:all_x` when every x register dies (a call),
  # `:frame` when the y registers are new or gone, or `:unknown` for an instruction not modelled.
  defp writes(instruction) when is_atom(instruction) do
    cond do
      instruction in @no_write -> []
      instruction in [:send, :build_stacktrace, :raw_raise, :bs_init_writable] -> :all_x
      true -> :unknown
    end
  end

  defp writes({:move, _src, dst}), do: [dst]
  defp writes({:swap, left, right}), do: [left, right]
  defp writes({:trim, _, _}), do: []
  defp writes({:init_yregs, {:list, ys}}), do: ys
  defp writes({op, y}) when op in [:kill, :init], do: [y]
  defp writes({op, y}) when op in [:catch_end, :try_case], do: {:all_x, [y]}
  defp writes({:try_end, y}), do: [y]
  defp writes({op, y, _label}) when op in [:try, :catch], do: [y]
  defp writes(instruction) when elem(instruction, 0) in @frames, do: :frame
  defp writes({op, _, _}) when op in @calls, do: :all_x
  defp writes({op, _, _, _}) when op in @calls, do: :all_x
  defp writes(instruction) when elem(instruction, 0) in @dynamic_calls, do: :all_x
  defp writes({:apply_last, _, _}), do: []
  defp writes({:make_fun2, _, _, _, _}), do: :all_x
  defp writes({:make_fun3, _, _, _, dst, _}), do: [dst]
  defp writes({:bif, _name, _fail, _args, dst}), do: [dst]
  defp writes({:gc_bif, _name, _fail, _live, _args, dst}), do: [dst]
  defp writes({:get_tuple_element, _src, _index, dst}), do: [dst]
  defp writes({op, _src, dst}) when op in [:get_hd, :get_tl], do: [dst]
  defp writes({:get_list, _src, head, tail}), do: [head, tail]
  defp writes({:put_list, _head, _tail, dst}), do: [dst]
  defp writes({:put_tuple2, dst, _list}), do: [dst]
  defp writes({:put_tuple, _arity, dst}), do: [dst]

  defp writes({op, _fail, _src, dst, _live, _list}) when op in [:put_map_assoc, :put_map_exact],
    do: [dst]

  defp writes({:get_map_elements, _fail, _src, {:list, pairs}}),
    do: pairs |> Enum.drop(1) |> Enum.take_every(2)

  defp writes({:bs_create_bin, _fail, _alloc, _live, _unit, dst, _list}), do: [dst]
  defp writes({op, _ctx, dst, _live}) when op in [:bs_get_tail, :bs_get_position], do: [dst]
  defp writes({:bs_start_match4, _fail, _live, _src, dst}), do: [dst]
  defp writes({:bs_match, _fail, _ctx, {:commands, commands}}), do: registers(commands, [])
  defp writes({:update_record, _hint, _size, _src, dst, _updates}), do: [dst]
  defp writes({:loop_rec, _fail, dst}), do: [dst]
  defp writes({:recv_marker_reserve, dst}), do: [dst]
  defp writes({:fmove, _src, dst}), do: registers(dst, [])
  defp writes({:fconv, _src, _dst}), do: []
  defp writes({op, _, _, _, _}) when op in [:fadd, :fsub, :fmul, :fdiv], do: []
  defp writes({:fnegate, _, _, _}), do: []
  defp writes({:raise, _, _}), do: []
  defp writes({:test, op, _fail, args}) when op in @list_dst_tests, do: [List.last(args)]
  defp writes({:test, _op, _fail, _live, _args, dst}), do: [dst]
  defp writes({:test, op, _fail, _args}) when op in @pure_tests, do: []
  defp writes({:test, op, _fail, _src, _list}) when op in @pure_tests, do: []
  defp writes({:test, op, _fail, _args}), do: if(type_test?(op), do: [], else: :unknown)
  defp writes(instruction) when elem(instruction, 0) in @no_write, do: []
  defp writes(_instruction), do: :unknown

  defp type_test?(op), do: op |> Atom.to_string() |> String.starts_with?("is_")

  defp drop(regs, dsts), do: Enum.reduce(dsts, regs, &Map.delete(&2, register(&1)))

  defp put(regs, dst, set) do
    if MapSet.size(set) == 0,
      do: Map.delete(regs, register(dst)),
      else: Map.put(regs, register(dst), set)
  end

  defp value(_regs, {:literal, string}) when is_binary(string),
    do: MapSet.new([{:literal, string}])

  defp value(regs, src), do: read(regs, src)

  defp read(regs, src), do: Map.get(regs, register(src), MapSet.new())

  defp register({:tr, reg, _type}), do: register(reg)
  defp register(reg), do: reg

  defp trimmed({:y, k}, n) when k >= n, do: {:y, k - n}
  defp trimmed({:y, _k}, _n), do: nil
  defp trimmed(reg, _n), do: reg

  defp registers({:literal, _}, acc), do: acc
  defp registers({:x, _} = reg, acc), do: [reg | acc]
  defp registers({:y, _} = reg, acc), do: [reg | acc]
  defp registers({:tr, reg, _type}, acc), do: [reg | acc]
  defp registers(list, acc) when is_list(list), do: Enum.reduce(list, acc, &registers/2)

  defp registers(tuple, acc) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.reduce(acc, &registers/2)

  defp registers(_other, acc), do: acc
end
