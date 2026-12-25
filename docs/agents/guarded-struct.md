# guarded_struct: how Mishka Installer shapes data

A new struct or map-shaped value in this repo is a guarded_struct. Never write `defstruct`, a hand-made `new/1`, or several small modules for one shape.
Read this page before you declare data; read the package's own rules before you use a feature.

The shapes here:

- `MishkaInstaller.Event.Event` (`lib/event/event.ex`): a registered plugin.
- `MishkaInstaller.Installer.Installer` (`lib/installer/installer.ex`): an installed package.

Each is a row of a Mnesia table too: `lib/helper/record.ex` writes and reads both, and an edit goes through `builder({:root, data, :edit})`. A field
added to one is a new column, and a table a project has already does not get it by itself: say in the PR how an old table is read.

Two things are no such shape: the state of `MishkaInstaller.MnesiaRepo`, an older `defstruct` (`TODO.md`), and the options of `Hook.call/3`, a
keyword list read on the hot path.

The pattern to follow is Mishka Automation's (owner, 2026-12-22): one nested shape, made through `builder/1`, in place of
several small struct modules. When you touch a shape that is still several files, make it one and delete the rest. The large one to copy is
`mishka_automation/lib/mishka_automation/workflow/definition.ex`: a whole definition with its trigger, inputs, steps, edges and
limits, nested to the bottom.

## The rule

Hard rule 13 in full. **guarded_struct for every shape, in its advanced form**: every struct and map-shaped value; never `defstruct`, a hand-made `new/1` or several small
modules for one shape. **The pattern of Mishka Automation with guarded_struct is always the preferred one** (owner,
2026-12-22): one nested shape made through `builder/1` in place of several small struct modules, so files go away. Look for
the option that says it before writing code. Which option: the table below.

## Where the truth is

- The package's usage rules: `deps/guarded_struct/usage-rules.md` and `usage-rules/*.md`. One file per topic: `dsl`, `derive`, `conditional`,
  `core-keys`, `validators`, `ash`, `api`, `errors`, `extensions`.
- The runnable walkthrough: `deps/guarded_struct/guidance/guarded-struct.livemd`.
- Docs: https://hexdocs.pm/guarded_struct.
- Mishka code that uses it, in public repos: `mishka_cms_core/lib/mishka_cms_core/sidebar.ex` and `ui_kit/contract.ex`.

## Pick the feature from the shape

| The data | Use | Not |
|---|---|---|
| A flat record with rules | `field` with `derives:` | `defstruct` + a `validate/1` |
| A record inside a record | `sub_field :x, struct() do … end` | a second module by hand |
| A list of records | `sub_field :xs, list(struct()), structs: true do … end` | `Enum.map` over a hand-made `new/1` |
| A shape already defined elsewhere | `field :x, struct(), struct: Mod` / `structs: Mod` | copying its fields |
| One key, several possible shapes (settings by their kind) | `conditional_field` with a `validator:` per child, `hint:` on each | `case` on a type key |
| Input that must not reach the struct (a confirmation) | `virtual_field` + `main_validator` | dropping it by hand later |
| Free-form, attacker-controlled maps (webhook payload, metadata) | `dynamic_field` (keys never become atoms) | `field :x, :map` |
| A value set by the system (id, timestamps) | `auto: {Mod, :fun}` | setting it in the caller |
| A value copied from elsewhere in the input (site, actor) | `from: "root::site_id"` | copying it in the caller |
| A field allowed only with another one | `on: "path"`, or `domain: "!role=String[admin]"` to compare | an `if` in a validator |
| Unknown keys must be refused | `authorized_fields: true` on the section or the `sub_field` | `Map.take` |
| Rules across fields | `main_validator: {Mod, :fun}` | a check after `builder/1` |
| A rule used in many places | a derive extension (`use GuardedStruct.Derive.Extension`) | a copied validator |

## One shape, nested: not four modules

```elixir
defmodule MyApp.Example.Rate do
  use GuardedStruct

  guardedstruct authorized_fields: true do
    field :id, String.t(), auto: {Ecto.UUID, :generate}
    field :site_id, String.t(), from: "root::site_id", enforce: true

    field :kind, String.t(),
      enforce: true,
      derives: "sanitize(trim, downcase) validate(enum=String[flat::by_weight])"

    field :name, String.t(), derives: "sanitize(trim, squish) validate(string, not_empty, max_len=120)"

    sub_field :days, struct(), authorized_fields: true do
      field :from, integer(), default: 1, derives: "validate(integer, min_len=0, max_len=60)"
      field :to, integer(), default: 3, derives: "validate(integer, min_len=0, max_len=60)"
    end

    sub_field :places, list(struct()), structs: true do
      field :country, String.t(), enforce: true, derives: "validate(string, not_empty)"
    end

    conditional_field :settings, any(), priority: true do
      field :settings, struct(), struct: MyApp.Example.Flat,
        validator: {MyApp.Example.Checks, :flat}, hint: "flat"

      field :settings, struct(), struct: MyApp.Example.ByWeight,
        validator: {MyApp.Example.Checks, :by_weight}, hint: "by_weight"
    end

    dynamic_field :metadata
  end
end
```

`builder/1` returns `{:ok, %Rate{days: %Rate.Days{}, places: [%Rate.Places{}], …}}` or
`{:error, [%{field:, action:, message:}]}`. The submodules (`Rate.Days`, `Rate.Places`) are generated;
their types are linked in `t()`. Check every op above against `deps/guarded_struct/usage-rules/derive.md` before copying:
the example shows the shape, not a tested contract.

- **One way in.** Every caller and a test make the value through the same `builder/1`, so the same rules and the same errors apply
  everywhere.
- **A list always answers a list**: a list `sub_field` says `structs: true, default: []`. Without the default a missing list
  is `nil`, and every reader has to ask.
- **What is stored was built**, and what runs later reads only the built shape.
- **Tests:** one builder test per kind, and the rules between the parts.

## A main_validator sees the input, not the struct

Read in `deps/guarded_struct/lib/guarded_struct/runtime.ex`:

- It runs **before** the fields' `derives`, on the values as given: a `type` of `" STRING "` is not
  trimmed or downcased yet. Clean what you compare inside the validator.
- It gets **only the keys the input has**: a missing key is not there with its default. Read with
  `Map.get(attrs, key)`, never `%{attrs | key: …}` or a pattern on the key.
- It gets `sub_field` and `structs:` data as they were given, not built, and a `sub_field` with `default: %{}` is
  built only when the key was sent; when it is missing the struct holds the raw `%{}`. So a part
  that must always be built is a plain `map()` field the main validator builds with its own
  module.
- When a rule needs the built children
  (unique names across a list), make the slot a plain `list()` field and build each item in the
  main validator with the child module's `builder/1`.
- Declare a field's type as a type, `String.t()` or `boolean()`, not `:string`: the second argument
  is the typespec, and `:string` makes it the atom, which Dialyzer then reports.

## Rules

1. Sanitize, then validate, in `derives:`; never in the caller.
2. Nest with `sub_field` / `structs: true` / `conditional_field`; split into its own module only
   when another shape reuses it, then point at it with `struct:` / `structs:`.
3. Every input from outside passes `authorized_fields: true` and
   `dynamic_field` for its free-form part.
4. Errors stay in guarded_struct's shape (`{:error, [error_map]}`); show them with their `field`.
5. A rule needed twice becomes a derive extension, not a copied `validator:`.
6. `Module.builder/1` is the only way to make the struct; never `%Module{}` with raw input.
