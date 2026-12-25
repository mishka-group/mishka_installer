# Settings of Mishka Installer

All are keys of `config :mishka_installer`, read while the system runs, so your runtime config is the place for them.

```elixir
config :mishka_installer,
  project_path: "/data",
  extensions_path: "/data/extensions",
  allowlist: [
    url_hosts: ["packages.example.com"],
    github_repos: ["my-org/my_plugin"],
    require_checksum: true
  ]

config :mishka_installer, MishkaInstaller.MnesiaRepo, mnesia_dir: "/data/mnesia"
```

| Key | Default | What it does |
|---|---|---|
| `:project_path` | none: set it, or `:extensions_path` | the root of the extensions folder; the environment variable `PROJECT_PATH` wins over it |
| `:project_env` | the env the library was compiled in | the name in the default paths; the environment variable `MIX_ENV` wins over it |
| `:extensions_path` | `<project_path>/deployment/<env>/extensions` | where packages are unpacked; a `:path` install must be inside it |
| `:allowlist` | nothing is allowed | `url_hosts:` and `github_repos:` a download may come from, `protected_apps:` that no install or uninstall may touch (default `["mishka_installer"]`), `require_checksum:` (default `false`) |
| `:archive_limits` | `max_bytes: 500_000_000`, `max_entries: 10_000` | how large a package may be once unpacked |
| `:proxy` | none | options of `Req` for a proxy |
| `:downloader_req_options` | none | other options of `Req` for a download, such as a `Req.Test` plug |

`MishkaInstaller.MnesiaRepo` has its own list:

| Key | Default | What it does |
|---|---|---|
| `mnesia_dir:` | `.mnesia/<env>`, from the folder the system runs in | where the store is kept |
| `cluster_nodes:` | `:auto` | `:auto` and `[]`: this node owns the store. A list: this node drops its own store and copies that of the nodes named. Run one node with `:auto`, and point the others at it |
| `dynamic_membership:` | `true` | join a node of that list when it connects after boot; without a list it does nothing |
| `essential:` | the library's two tables | modules whose tables are made at boot |
| `wait_timeout:`, `wait_retries:` | `60_000`, `5` | how long (ms) to wait for the tables, and how many times |

Mnesia does not heal a cluster that split: it emits `[:mishka_installer, :mnesia, :inconsistent_database]`, and a person decides which side stays.

## In production

- Put the extensions folder and the Mnesia folder on a disk that stays. Without them, plugins that were stopped are on again after a deploy, and installed packages are gone.
- The store belongs to the name of its node. When the node gets another name, it does not open; keep the name the same.
- Leave `require_checksum: true` on when packages are downloaded.
