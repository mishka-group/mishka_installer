# An ephemeral plugin on a node without its module

- **Done**: branch `fix/a-missing-ephemeral-plugin`, one commit. The pull request waits for the owner's push.
- **What changed**: `EventHandler` builds an event's chain without an ephemeral plugin whose module this node does not hold
  (`on_this_node/2`). It stays, and the event cannot run, when another plugin of the event depends on it. Any other missing plugin
  still makes the event "cannot run". `Event.register/3` of an ephemeral plugin another node already wrote rebuilds the event.
- **Checks**: three of the four new tests fail without the change; the fourth holds what must stay. All 379 tests and Credo pass. The
  missing module is tried on one node, with the record another node would have written; two real nodes were not run. `mix ci` was not
  run: the pull request's CI is the gate.
- **Files for agents**: usage rules, glossary, changelog and index updated. Not needed: skill, shapes, guide, ADR, friction, todo.
- **Guessed**: nothing.
- **Next**: a release of 0.1.20, which Mishka Automation's taps in a cluster need. `mix.exs` still says 0.1.19.
- **Known**: `unregister_gone/1` on boot also drops an ephemeral plugin that lives on another node from the shared table. Every node
  hears that as `:unregister`, and the one that holds the module has to register it again, as Mishka Automation's taps do.
- **Questions for the owner**: none.
