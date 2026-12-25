# The map: our repos, and where a file goes

Two questions: **which repo** holds the thing, and **which folder** of this one. Read it before you add a file, a folder or a
dependency, and before you write something another repo may have already.

## The repos

All on `https://github.com/mishka-group/<name>`. To read one: a sibling checkout (`../<name>`) first, then `deps/<name>`, then GitHub.

| Repo | What it is for | Go there when |
|---|---|---|
| **The CMS** | | |
| `mishka_cms` | the Phoenix app that people run: config, installed extensions, demo image, the shared CI workflows | wiring an extension in, CI |
| `mishka_cms_core` | the engine: sites (tenants), accounts, permissions, settings, runtime pages and components, translations, mail, notifications, jobs | anything every extension needs; the reference for patterns |
| `mishka_cms_builder` | the visual editor of pages, layouts and components | the canvas, its panels, drag and drop |
| **Extensions of the CMS** | | |
| `mishka_blog` | posts, bloggers, comments, ratings, feeds | the reference for an extension |
| `mishka_document` | versioned docs in many languages, with reviews | the reference for an extension |
| `mishka_automation` | workflows, AI models and agents, MCP, channels, knowledge | anything with AI: other extensions ask it |
| `mishka_commerce` | the shop: products, stock, carts, orders | selling; still being built |
| `mishka_cms_migration` | brings a WordPress site into the CMS | imports from another system |
| `mishka_cms_auth_google`, `_github`, `_slack`, `_discord` | one sign-in provider each, as a plugin | the smallest real examples of a plugin |
| **Libraries, usable without the CMS** | | |
| `mishka_installer` | plugins, events and hooks | an extension point |
| `mishka_gervaz` | admin tables and forms as a DSL on Ash resources | a table, a form, a field type, an error a person sees |
| `guarded_struct` | structs with validation, sanitizing and nesting | the shape of an input, an option or an answer |
| `mishka_pay` | payments: Stripe, PayPal, more as plugins | any payment; the model for a package's `mix ci`, `AGENTS.md` and test kit |
| `mishka_slug` | slugs that keep the script of the language | an address made from a title |
| `mishka_chelekom` | UI components for Phoenix and LiveView | a component; also how we write Igniter tasks |

Private repos are not listed here, since this page may stand in a public one.

### Who depends on whom

```
guarded_struct
  ├─ mishka_installer ── mishka_pay
  ├─ mishka_slug
  └─ mishka_chelekom
mishka_gervaz

mishka_cms_core          uses installer, guarded_struct, gervaz, slug; so do most extensions
  ├─ mishka_cms_builder
  ├─ mishka_cms_auth_*
  └─ the extensions      blog, document, automation, migration; commerce also uses pay
        └─ mishka_cms    the host; ships with the builder, blog, document and the sign-ins
```

A dependency points up in this tree, never down: the core knows no extension, and a library knows no CMS. What two extensions
share goes into the core or a library. One extension reaches another as an optional dependency only: through its events, or with
modules that are compiled only when the other one is there. Such optional ones today: automation knows the builder, migration the blog.

## This project

```
mishka_installer/
├── AGENTS.md                    the rules, read first; CLAUDE.md, GEMINI.md, .cursorrules only point to it
├── README.md                    what a person gets, how to install
├── GLOSSARY.md                  one word for one idea
├── FRICTION.md  TODO.md         what an agent had to guess; the known gaps
├── CHANGELOG.md  SECURITY.md
├── usage-rules.md, usage-rules/ for who builds on this package; ships with it
├── dependency-rules.md          for links to the rules of the dependencies; none yet
├── mix.exs                      plain Hex requirements; the `ci` alias
│
├── lib/                         the folders are lib/<area>/, not lib/mishka_installer/<area>/
│   ├── mishka_installer.ex      the project path and env; the PubSub helpers of the library's own processes
│   ├── application.ex           the supervision tree; in the test env only the PubSub starts
│   ├── mnesia_repo.ex           boots Mnesia, makes the tables, joins a cluster, checks health
│   ├── queue_assistant.ex       a FIFO queue, so one compile or install runs at a time
│   ├── event/
│   │   ├── hook.ex              `use MishkaInstaller.Event.Hook`, call/3, profile and health
│   │   ├── event.ex             the record of a plugin: register, start, stop, enable, unregister, dependencies
│   │   ├── event_handler.ex     compiles events one at a time, on every node
│   │   ├── module_state_compiler.ex   makes the module of an event, which call/3 runs
│   │   ├── plugin_supervisor.ex a group of plugins with its own restart budget
│   │   └── discovery.ex, discovery/bytecode.ex   the events an app fires, read from its .beam files
│   ├── installer/
│   │   ├── installer.ex         install, uninstall, async_install, and the record of an installed package
│   │   ├── downloader.ex        fetches a package: URL, GitHub tag or latest release; https and known hosts only
│   │   ├── library_handler.ex   unpacks inside limits, sets the code path, starts and unloads the app
│   │   └── compile_handler.ex   the install queue; replays every installed package at boot
│   └── helper/                  mnesia_assistant.ex and its folder (the :mnesia calls), record.ex (the functions
│                                both tables share), uuid.ex, extra.ex
├── bench/hook_call.exs          measures call/3 and the registry reads; not in the package
├── guidance/event/hook.livemd   a Livebook on hooks
├── test/
│   ├── event/  installer/  helper/   the same folders as lib/
│   ├── support/                 plugins for the tests (mishka_plugin/), a small pre-built package, wait and stop helpers
│   ├── integration/production_release/   an app that is built as a release and restarted
│   └── mishka_installer/agent_files_test.exs   keeps the files for agents true
│
├── docs/
│   ├── INDEX.md                 every page, start here
│   ├── STRUCTURE.md             this page
│   ├── principles/              how we write Elixir in any project
│   ├── agents/                  how it is done here, one topic a page
│   ├── adr/                     decisions, with their reasons
│   ├── artifacts/  handoffs/    illustrated guides; work passed on
│   └── REVIEW.md  contracts.md  guardrails.md
├── .claude/
│   ├── skills/                  the steps of a job
│   ├── hooks/                   stops commands that lose work
│   └── settings.json            what an agent may do
├── .github/                     CI and release, thin callers of the shared workflows, and small ones of its own
├── .githooks/                   the check before a commit, the notes before a push
└── LICENSES/  REUSE.toml        the licence of each file
```

## Where does it go?

| You have | It goes to |
|---|---|
| what a plugin author calls or sets | `lib/event/hook.ex`, its line in `usage-rules.md` |
| a change of a plugin's status or its dependencies | `lib/event/event.ex` |
| a call of `:mnesia` | `lib/helper/mnesia_assistant/`; what both tables need is in `lib/helper/record.ex` |
| a source a package can come from | `lib/installer/downloader.ex`, and its check in `lib/installer/installer.ex` |
| an event or a telemetry event | the module that emits it, its moduledoc, and `usage-rules/events.md` |
| a setting | the moduledoc of the module that reads it, and `usage-rules/settings.md` |
| code one part uses | that part's `__` folder |
| code two parts use | the closest folder that holds both; the table of helpers has the details |
| a rule for agents | the page of its topic; one line in `AGENTS.md` only when every task needs it |
| a reason somebody will ask for | a decision in `adr/` |

How a folder with `__` names its module, the rules for helpers, and the trees of the core, the builder and the host: the
`mishka-code-design` skill, `references/structure.md`. This library has no such folder yet.
