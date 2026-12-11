defmodule MishkaInstaller.Event.DiscoveryPropertyTest do
  @moduledoc """
  `MishkaInstaller.Event.Discovery` reports every event a program fires, as a literal or through a
  name function, and nothing else, with the functions that fire it and the `via` they call.

  A generated program has 1 to 3 chains, each the hook (`call` or `call!`, 2 or 3 arguments) behind
  0 to 4 wrapper hops spread over the modules `W0`..`W2`. A hop takes the name at any argument
  position and hands it on with a plain call, from inside a `fn`, or from inside a `&` capture; a
  hop in the same module as the one above it may be private. Fire sites in `C0` and `C1` hand names
  to a chain in one shape each: a direct call, a pipe, a closure or capture with the name inside or
  bound outside, `if`, `case`, a name kept in a stack register across calls, `try`, `receive`, a
  multi-clause function, and `with` firing from its body or its `else`. A name is a literal or a
  name function, a chain of 1 to 3 zero-arity functions over `N0` and `N1`, and a later site may
  reuse it.

  Sites whose names must not be found are mixed in: a name overwritten before the call, a literal
  handed to a function that is not the hook or at the payload position, a name read from a map,
  passed through `apply`, or built by interpolation, a term that is not a string, and a name
  function nothing calls.

  The generators keep each choice raw (an integer, an atom) and `render/2` fits it to the program,
  so a failing program shrinks towards fewer chains, hops and sites, and simpler names.
  """
  use ExUnit.Case, async: true
  import ExUnitProperties
  import StreamData
  alias MishkaInstaller.Event.Discovery
  @moduletag :property

  @hook MishkaInstaller.Event.Hook
  @chars [?a..?z, ?0..?9, ?_, ?:, ?-, ?., ?/, ?\s, ?#, ?{, ?}, ?", ?\\] ++
           [0xC0..0xFF, 0x391..0x3C9, 0x4E00..0x4FFF, 0x1F600..0x1F64F]

  property "a random program reports exactly the events it fires, with their functions and via" do
    prefix = "DiscoveryProp#{System.unique_integer([:positive])}"

    check all(program <- program(), max_runs: 100) do
      %{source: source, expected: expected} = render(program, prefix)
      found = found(source)

      assert found == expected, """
      #{inspect(program)} reports #{inspect(found, pretty: true)}
      but fires #{inspect(expected, pretty: true)}

      #{source}
      """
    end
  end

  # Compiles the program with no warning allowed, scans its stripped beams as a release would have
  # them, and unloads its modules and the compiler's temporary ones, so every run reuses the same
  # module names and the node does not grow. Answers each event found with its functions and via.
  defp found(source) do
    {compiled, diagnostics} = Code.with_diagnostics(fn -> Code.compile_string(source) end)

    beams =
      for {module, binary} <- compiled do
        {:ok, {^module, stripped}} = :beam_lib.strip(binary)
        :code.delete(module)
        :code.purge(module)
        {:generated, stripped}
      end

    {:ok, _purged} = Code.purge_compiler_modules()
    assert diagnostics == []

    for %{apps: apps} = entry <- Discovery.scan(beams: beams),
        :generated in apps,
        into: %{},
        do: {entry.event, Map.take(entry, [:functions, :via])}
  end

  ####################################################################################
  ######################## (▰˘◡˘▰) Generators (▰˘◡˘▰) ##########################
  ####################################################################################
  defp program() do
    gen all(
          chains <- list_of(chain(), min_length: 1, max_length: 3),
          found <- list_of(found_site(), min_length: 1, max_length: 8),
          absent <- list_of(absent_site(), max_length: 3),
          orphan <- one_of([constant(nil), literal()])
        ) do
      %{chains: chains, found: found, absent: absent, orphan: orphan}
    end
  end

  defp chain() do
    gen all(
          hook <- member_of([:call, :call!]),
          arity <- member_of([2, 3]),
          hops <- list_of(hop(), max_length: 4)
        ) do
      %{hook: {hook, arity}, hops: hops}
    end
  end

  defp hop() do
    fixed_map(%{
      arity: integer(1..4),
      pos: integer(0..3),
      payload: integer(0..2),
      kind: member_of([:plain, :fn, :capture]),
      module: integer(0..2),
      private: boolean()
    })
  end

  defp found_site() do
    one_of([
      site(:direct, 1),
      site(:pipe, 1),
      site(:closure_fn, 1),
      site(:closure_env, 1),
      site(:capture, 1),
      site(:capture_env, 1),
      site(:if, 2),
      site(:case, 2..4),
      site(:bound, 1),
      site(:try, 2, 2),
      site(:receive, 2),
      site(:multi, 2..3),
      site(:with, 2, 2)
    ])
  end

  defp absent_site() do
    one_of([
      site(:overwritten, 1, 3),
      site(:decoy, 1, 3),
      site(:payload, 1),
      site(:map, 2),
      site(:apply, 1, 4),
      site(:interpolated, 1),
      site(:not_string, 1, 4)
    ])
  end

  defp site(shape, count, variants \\ 1) do
    {min, max} = if is_integer(count), do: {count, count}, else: {count.first, count.last}

    gen all(
          names <- list_of(name(), min_length: min, max_length: max),
          variant <- integer(0..(variants - 1)),
          chain <- integer(0..2),
          module <- integer(0..1)
        ) do
      %{shape: shape, names: names, variant: variant, chain: chain, module: module}
    end
  end

  defp name() do
    function =
      gen all(lit <- literal(), hops <- list_of(integer(0..1), min_length: 1, max_length: 3)) do
        {:function, lit, hops}
      end

    reuse = gen(all(k <- integer(0..7), lit <- literal(), do: {:reuse, k, lit}))
    one_of([map(literal(), &{:literal, &1}), function, reuse])
  end

  defp literal(), do: map(string(@chars, max_length: 24), &("gen:" <> &1))

  ####################################################################################
  ########################### (▰˘◡˘▰) Render (▰˘◡˘▰) ###########################
  ####################################################################################
  defp render(program, prefix) do
    st = %{p: prefix, n: 0, modules: %{}, names: [], expected: %{}}
    {chains, st} = program.chains |> Enum.with_index() |> Enum.map_reduce(st, &chain/2)
    sites = Enum.map(program.found, &{&1, "s"}) ++ Enum.map(program.absent, &{&1, "u"})

    st =
      sites
      |> Enum.with_index()
      |> Enum.reduce(st, fn {{site, kind}, i}, st ->
        chain = Enum.at(chains, rem(site.chain, length(chains)))
        place(site, "#{kind}#{i}", chain, st)
      end)

    st =
      st
      |> orphan(program.orphan)
      |> add("Decoy", "def keep(a, b), do: {a, b}")
      |> add("Decoy", "def later(a, b), do: Task.start(fn -> {a, b} end)")

    %{source: source(st), expected: expected(st)}
  end

  defp chain({%{hook: {name, arity}, hops: hops}, c}, st) do
    hook = %{
      full: "MishkaInstaller.Event.Hook.#{name}",
      local: nil,
      module: nil,
      private: false,
      pos: 0,
      arity: arity,
      extra: if(arity == 3, do: %{2 => "[]"}, else: %{}),
      via: {@hook, name, arity}
    }

    depth = length(hops)

    hops
    |> Enum.with_index(1)
    |> Enum.reduce({hook, st}, fn {hop, h}, {inner, st} ->
      hop(hop, "w#{c}_#{h}", h == depth, inner, st)
    end)
  end

  defp hop(hop, fun, top?, inner, st) do
    {arity, pos, payload_pos} = positions(hop, top?, inner)
    payload = if payload_pos, do: "a#{payload_pos}", else: ":none"
    private = hop.private and not top?

    {module, callee} =
      if inner.private, do: {inner.module, inner.local}, else: {"W#{hop.module}", inner.full}

    callable = %{
      full: "#{st.p}.#{module}.#{fun}",
      local: fun,
      module: module,
      private: private,
      pos: pos,
      arity: arity,
      extra: %{},
      via: {Module.concat(st.p, module), String.to_atom(fun), arity}
    }

    keyword = if private, do: "defp", else: "def"
    params = params(arity, [pos, payload_pos])
    body = hop_body(hop_kind(hop.kind, inner), callee, inner, "a#{pos}", payload)
    {callable, add(st, module, "#{keyword} #{fun}(#{params}), do: #{body}")}
  end

  # The hop's arity (the top one takes a payload too), the position of the name, and the position
  # of the payload it hands on, when the hop below takes one.
  defp positions(hop, top?, inner) do
    arity = if top?, do: max(hop.arity, 2), else: hop.arity
    pos = rem(hop.pos, arity)

    payload_pos =
      if arity > 1 and payload?(inner), do: rem(pos + 1 + rem(hop.payload, arity - 1), arity)

    {arity, pos, payload_pos}
  end

  defp params(arity, used),
    do: Enum.map_join(0..(arity - 1), ", ", &if(&1 in used, do: "a#{&1}", else: "_a#{&1}"))

  defp hop_kind(:capture, inner), do: if(payload?(inner), do: :capture, else: :fn)
  defp hop_kind(kind, _inner), do: kind

  defp hop_body(:plain, callee, inner, name, payload), do: call(callee, inner, name, payload)

  defp hop_body(:fn, callee, inner, name, payload),
    do: "Task.start(fn -> #{call(callee, inner, name, payload)} end)"

  defp hop_body(:capture, callee, inner, name, payload),
    do: "Enum.each(List.wrap(#{payload}), &#{call(callee, inner, name, "&1")})"

  defp payload?(callable), do: callable.arity > map_size(callable.extra) + 1

  defp args(callable, name, payload) do
    for i <- 0..(callable.arity - 1) do
      cond do
        i == callable.pos -> name
        Map.has_key?(callable.extra, i) -> callable.extra[i]
        true -> payload
      end
    end
  end

  defp call(callee, callable, name, payload),
    do: "#{callee}(#{Enum.join(args(callable, name, payload), ", ")})"

  defp fire(chain, name, payload), do: call(chain.full, chain, name, payload)

  defp capture(chain, name), do: "&#{fire(chain, name, "&1")}"

  # A name as code, with the literal it stands for.
  defp name({:literal, lit}, st), do: {{inspect(lit), lit}, st}

  defp name({:reuse, _k, lit}, %{names: []} = st), do: name({:literal, lit}, st)
  defp name({:reuse, k, _lit}, st), do: {Enum.at(st.names, rem(k, length(st.names))), st}

  defp name({:function, lit, modules}, st) do
    n = st.n + 1

    {{module, fun}, st} =
      modules
      |> Enum.with_index(1)
      |> Enum.reduce({{nil, nil}, st}, fn {m, k}, {{below_module, below}, st} ->
        module = "N#{m}"
        fun = "n#{n}_#{k}"

        body =
          cond do
            below == nil -> inspect(lit)
            below_module == module -> "#{below}()"
            true -> "#{st.p}.#{below_module}.#{below}()"
          end

        {{module, fun}, add(st, module, "def #{fun}, do: #{body}")}
      end)

    named = {"#{st.p}.#{module}.#{fun}()", lit}
    {named, %{st | n: n, names: st.names ++ [named]}}
  end

  defp orphan(st, nil), do: st
  defp orphan(st, lit), do: add(st, "N0", "def orphan, do: #{inspect(lit)}")

  ####################################################################################
  ########################### (▰˘◡˘▰) Sites (▰˘◡˘▰) ############################
  ####################################################################################
  defp place(site, f, chain, st) do
    {names, st} = Enum.map_reduce(site.names, st, &name/2)
    {lines, arity, found} = shape(site.shape, site.variant, f, chain, names, st.p)
    module = "C#{site.module}"
    mfa = {Module.concat(st.p, module), String.to_atom(f), arity}

    expected =
      Enum.reduce(found, st.expected, fn lit, acc ->
        Map.update(acc, lit, {[mfa], [chain.via]}, fn {fs, vs} ->
          {[mfa | fs], [chain.via | vs]}
        end)
      end)

    Enum.reduce(lines, %{st | expected: expected}, &add(&2, module, &1))
  end

  defp lits(names), do: Enum.map(names, &elem(&1, 1))

  defp shape(:direct, _v, f, c, [{n, _}] = names, _p),
    do: {["def #{f}(x), do: #{fire(c, n, "x")}"], 1, lits(names)}

  defp shape(:pipe, _v, f, c, [{n, _}] = names, _p) do
    [first | rest] = args(c, n, "x")
    {["def #{f}(x), do: #{first} |> #{c.full}(#{Enum.join(rest, ", ")})"], 1, lits(names)}
  end

  defp shape(:closure_fn, _v, f, c, [{n, _}] = names, _p),
    do: {["def #{f}(xs), do: Enum.each(xs, fn x -> #{fire(c, n, "x")} end)"], 1, lits(names)}

  defp shape(:closure_env, _v, f, c, [{n, _}] = names, _p) do
    line = """
    def #{f}(xs) do
      event = #{n}
      Enum.each(xs, fn x -> #{fire(c, "event", "x")} end)
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:capture, _v, f, c, [{n, _}] = names, _p),
    do: {["def #{f}(xs), do: Enum.map(xs, #{capture(c, n)})"], 1, lits(names)}

  defp shape(:capture_env, _v, f, c, [{n, _}] = names, _p) do
    line = """
    def #{f}(xs) do
      event = #{n}
      Enum.map(xs, #{capture(c, "event")})
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:if, _v, f, c, [{n1, _}, {n2, _}] = names, _p) do
    line = """
    def #{f}(x) do
      event = if x, do: #{n1}, else: #{n2}
      #{fire(c, "event", "x")}
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:case, _v, f, c, names, _p) do
    {last, _} = List.last(names)

    clauses =
      names
      |> Enum.drop(-1)
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {{n, _}, k} -> "    :k#{k} -> #{n}" end)

    line = """
    def #{f}(x) do
      event =
        case x do
    #{clauses}
          _ -> #{last}
        end

      #{fire(c, "event", "x")}
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:bound, _v, f, c, [{n, _}] = names, p) do
    line = """
    def #{f}(x, y) do
      a = #{p}.Decoy.keep(x, y)
      event = #{n}
      b = #{p}.Decoy.keep(a, y)
      kept = #{p}.Decoy.keep(b, x)
      #{fire(c, "event", "kept")}
    end
    """

    {[line], 2, lits(names)}
  end

  defp shape(:try, v, f, c, [{n1, _}, {n2, _}] = names, _p) do
    handler =
      if v == 0,
        do: "rescue\n    e -> #{fire(c, n2, "e")}",
        else: "catch\n    kind, reason -> #{fire(c, n2, "{kind, reason}")}"

    line = """
    def #{f}(x) do
      event = #{n1}

      try do
        size = Enum.count(x)
        #{fire(c, "event", "{x, size}")}
      #{handler}
      end
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:receive, _v, f, c, [{n1, _}, {n2, _}] = names, _p) do
    line = """
    def #{f}(x) do
      event = #{n1}

      receive do
        {:go, y} -> #{fire(c, "event", "y")}
      after
        0 -> #{fire(c, n2, "x")}
      end
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:multi, _v, f, c, names, _p) do
    {last, _} = List.last(names)

    clauses =
      names
      |> Enum.drop(-1)
      |> Enum.with_index()
      |> Enum.map(fn {{n, _}, k} -> "def #{f}(:k#{k}, x), do: #{fire(c, n, "x")}" end)

    {clauses ++ ["def #{f}(_, x), do: #{fire(c, last, "x")}"], 2, lits(names)}
  end

  defp shape(:with, 0, f, c, [{n1, _}, {n2, _}] = names, _p) do
    line = """
    def #{f}(x) do
      with {:ok, y} <- Map.fetch(x, :k), event = #{n1} do
        #{fire(c, "event", "y")}
      else
        _ -> #{fire(c, n2, "x")}
      end
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:with, 1, f, c, [{n1, _}, {n2, _}] = names, _p) do
    line = """
    def #{f}(x) do
      event = #{n2}

      with {:ok, y} <- Map.fetch(x, :k) do
        #{fire(c, n1, "y")}
      else
        _ -> #{fire(c, "event", "x")}
      end
    end
    """

    {[line], 1, lits(names)}
  end

  defp shape(:overwritten, v, f, c, [{n, _}], p) do
    rename =
      Enum.at(["String.upcase(event)", "#{p}.Decoy.keep(event, x)", "event <> inspect(x)"], v)

    line = """
    def #{f}(x) do
      event = #{n}
      event = #{rename}
      #{fire(c, "event", "x")}
    end
    """

    {[line], 1, []}
  end

  defp shape(:decoy, v, f, _c, [{n, _}], p) do
    line =
      Enum.at(
        [
          "def #{f}(x), do: #{p}.Decoy.keep(#{n}, x)",
          "def #{f}(x), do: #{p}.Decoy.later(x, #{n})",
          "def #{f}(x), do: {x, String.length(#{n})}"
        ],
        v
      )

    {[line], 1, []}
  end

  defp shape(:payload, _v, f, c, [{n, _}], _p),
    do: {["def #{f}(x), do: #{fire(c, "x", n)}"], 1, []}

  defp shape(:map, _v, f, c, [{n1, _}, {n2, _}], _p),
    do: {["def #{f}(x, k), do: #{fire(c, "%{a: #{n1}, b: #{n2}}[k]", "x")}"], 2, []}

  defp shape(:apply, v, f, c, [{n, _}], _p) do
    {module, [fun]} = c.full |> String.split(".") |> Enum.split(-1)
    args = Enum.join(args(c, n, "x"), ", ")

    line =
      Enum.at(
        [
          "def #{f}(rest, _x), do: apply(MishkaInstaller.Event.Hook, :call, [#{n} | rest])",
          "def #{f}(m, fun), do: apply(m, fun, [#{n}, :payload])",
          "def #{f}(fun, x), do: apply(#{Enum.join(module, ".")}, fun, [#{args}])",
          "def #{f}(m, x), do: apply(m, :#{fun}, [#{args}])"
        ],
        v
      )

    {[line], 2, []}
  end

  defp shape(:interpolated, _v, f, c, [{_n, lit}], _p) do
    inner = inspect(lit) |> String.slice(1..-2//1)
    {["def #{f}(x), do: #{fire(c, "\"#{inner}\#{x}\"", "x")}"], 1, []}
  end

  defp shape(:not_string, v, f, c, [{_n, lit}], _p) do
    name =
      Enum.at([":not_a_string", "[#{inspect(lit)}]", "{#{inspect(lit)}}", "~c#{inspect(lit)}"], v)

    {["def #{f}(x), do: #{fire(c, name, "x")}"], 1, []}
  end

  ####################################################################################
  ########################## (▰˘◡˘▰) Output (▰˘◡˘▰) ############################
  ####################################################################################
  defp add(st, module, line),
    do: %{st | modules: Map.update(st.modules, module, [line], &[line | &1])}

  defp source(st) do
    Enum.map_join(Enum.sort(st.modules), "\n", fn {module, lines} ->
      body = lines |> Enum.reverse() |> Enum.join("\n")
      "defmodule #{st.p}.#{module} do\n#{body}\nend\n"
    end)
  end

  defp expected(st) do
    Map.new(st.expected, fn {lit, {functions, via}} ->
      {lit,
       %{
         functions: functions |> Enum.uniq() |> Enum.sort(),
         via: via |> Enum.uniq() |> Enum.sort()
       }}
    end)
  end
end
