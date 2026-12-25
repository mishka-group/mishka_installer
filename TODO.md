# Known gaps

A gap (something that cannot be done yet, or a proposed decision the code does not follow) has a line here. Delete the
line and every mention of the gap in the commit that fixes it.

- [ ] The shared checks of [my-ai-project-setup](https://github.com/shahryarjb/my-ai-project-setup) (its Credo checks, Credence, the
  usage-rules links, recon as a dependency) are not here yet;
  then `docs/guardrails.md` gets their rows.
- [ ] The older source files have no SPDX header, so `reuse lint` does not pass (hard rule 17). No workflow runs it.
- [ ] CI does not run Credo, Sobelow, Dialyzer and ExDNA; they are in `mix ci` alone.
- [ ] `use MishkaInstaller.Event.Hook` is a plain macro and no Spark DSL (hard rule 16).
- [ ] The state of `MishkaInstaller.MnesiaRepo` is a `defstruct` (hard rule 13).
- [ ] Error messages are English text with no gettext (hard rule 18).
- [ ] A plugin that throws or exits is not caught by `Hook.call/3`: [#125](https://github.com/mishka-group/mishka_installer/issues/125).
- [ ] No test kit for who writes a plugin ships in `lib/` (`docs/agents/testing.md`).
- [ ] `test/support/eventually.ex` asks again until a time is up, which `docs/principles/testing.md` does not allow; the broadcasts do not say
  which compile they come from.
