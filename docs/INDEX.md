# Mishka Installer: handbook index

Short pages for people and agents. A page that is not reachable from here fails
`test/mishka_installer/agent_files_test.exs`.

## The rules

| Page | Holds |
|---|---|
| [../AGENTS.md](../AGENTS.md) | the agent rules |
| [the `mishka-code-design` skill](../.claude/skills/mishka-code-design/SKILL.md) | how Mishka code is written |
| [the `verify` skill](../.claude/skills/verify/SKILL.md) | see a change working in a project that uses it |
| [the `elixir-otp-anti-pattern-audit` skill](../.claude/skills/elixir-otp-anti-pattern-audit/SKILL.md) | processes, hot paths and macros of this repo: what was found, and the checklist |
| [STRUCTURE.md](STRUCTURE.md) | all our repos and what each is for, and the tree of this one |
| [REVIEW.md](REVIEW.md) | what matters in a review here |
| [contracts.md](contracts.md) | fixed shapes: landing, report, commit, PR, issue, handoff |
| [guardrails.md](guardrails.md) | every check, what runs it and what it catches |
| [../dependency-rules.md](../dependency-rules.md) | for links to the usage rules of the dependencies; none yet |
| [../usage-rules.md](../usage-rules.md) | for who builds on Mishka Installer; [events and telemetry](../usage-rules/events.md), [settings](../usage-rules/settings.md) |
| [../GLOSSARY.md](../GLOSSARY.md) | the words this project uses |
| [../FRICTION.md](../FRICTION.md) | the guesses log |
| [../TODO.md](../TODO.md) | known gaps |
| [../SECURITY.md](../SECURITY.md) | how to report a security problem |
| [../README.md](../README.md) | what a person gets |

## Principles

[principles/README.md](principles/README.md): how we write Elixir in any project, one topic a page: simplicity, libraries, style, data,
errors, processes, telemetry, testing and performance.

## Guides

| Guide | About |
|---|---|
| [agents/working.md](agents/working.md) | clones, tests, code to copy, known gaps |
| [agents/guarded-struct.md](agents/guarded-struct.md) | shapes |
| [agents/generators.md](agents/generators.md) | Igniter, macros, DSLs |
| [agents/testing.md](agents/testing.md) | the test harness, and how a kit is built |
| [agents/domain.md](agents/domain.md) | glossary and decisions, how to use them |
| [agents/insider.md](agents/insider.md) | watching a running node |
| [agents/recon.md](agents/recon.md) | one question to a running node, the calls of a function |
| [agents/debugging-tools.md](agents/debugging-tools.md) | which tool for which problem: insider, recon, Argus |
| [agents/issue-tracker.md](agents/issue-tracker.md) | GitHub issues |
| [agents/triage-labels.md](agents/triage-labels.md) | labels |

## Decisions, guides, history

- [adr/README.md](adr/README.md): the decisions; the template is [adr/adr-template.md](adr/adr-template.md).
- [artifacts/README.md](artifacts/README.md): illustrated guides; none yet.
- [handoffs/README.md](handoffs/README.md): how a handoff is written.
- [handoffs/2026-12-25-ephemeral-on-another-node.md](handoffs/2026-12-25-ephemeral-on-another-node.md): an ephemeral plugin on a node without its module.
