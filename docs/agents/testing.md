# Testing

`test_helper.exs` gives every `assert_receive` 3 seconds and leaves out `:distributed` and `:production_release` ([working.md](working.md)).
In the test env the application starts only its PubSub, so a test starts the processes it needs, with a Mnesia folder of its own. Nearly every module is `async: false`: Mnesia, the registry and the compiled events are one for the node.

`test/support/` holds:

- `mishka_plugin/`: plugins on test events, some that depend on each other.
- `EbinFixture`: writes a small pre-built app, so the installer is tested with no compiler and no network.
- `ProcessHelpers.stop_if_running/1`: for a cleanup whose server may be gone.
- `Eventually`: asks until a compile is done. Use a broadcast or a telemetry event where one says enough.

A download is tested with `Req.Test`, through the `:downloader_req_options` setting.

- How a test waits, stays async and is proved: the `mishka-code-design` skill, `references/testing.md`, and `docs/principles/testing.md`.
- `async: true` by default. A test is `async: false` only when it changes something every test sees, and the reason is written at
  the top of the module.
- No network: outside calls go through a stub or a stand-in; live tests are tagged and excluded without their key.
- A mix task, when we ship one, is tested with `Igniter.Test`, including that a second run changes nothing.
- When a test waits on a message that never comes, watch the running node before guessing: [insider.md](insider.md), or
  [recon.md](recon.md) for one question.

## A feature comes with the tests that help build on it

A test here is not a check of one output after the fact. What a project writes against this library is a plugin, and it
should get a case it can run: one `use` line that runs the whole contract, as `use MishkaPay.ProviderCase` does. The kit would live in
`lib/`, so a project tests with what this suite runs on. There is none yet (`TODO.md`).

- A public function is tested by what it answers for a good input, a wrong one and none, not by its inner calls.
- A macro or a DSL is tested in a module the test defines: what it makes, and the error a person sees when they write it wrong.
- An error is asserted by its kind and fields, never by its whole text.
- An optional dependency is tested both ways where it can be: with it, and without it.

## Speed

Run `mix test --slowest 10` on what the change touched. A test over about one second is investigated before the commit: a sleep,
a real call, `async: false` without need, a compile in the test. What made it slow, if it can come back, becomes a `FRICTION.md` row
and then a check.
