# Glossary

One word for one thing.

| Word | Meaning |
|---|---|
| Project | the app that uses this library; the CMS is one of many |
| Event | a name, a string such as `after_success_login`, that an app calls with `Hook.call/3` and plugins register on |
| Plugin | a module with `use MishkaInstaller.Event.Hook` for one event; the word "hook" is for the module `Hook`, not for a plugin |
| Chain | the plugins of one event in the order they run, compiled into a module |
| Priority | 0 to 100, small first; plugins with the same number run by name |
| Depends | the plugins that must be active for this one to run; they run before it |
| Stopped | an operator switched the plugin off; only `enable` brings it back |
| Held | a plugin whose dependency is not active; the library releases it by itself |
| Cannot run | an event with a plugin that is started but not loaded: none of its plugins runs |
| Ephemeral | a plugin whose module lives only in the memory of the nodes that made it; the others run its event without it |
| Extension | in a plugin's record, the OTP app the plugin comes from |
| Package | a pre-built `ebin` folder with its `.app` file, which the installer loads |
| Replay | putting every installed package back on the code path and starting it at boot |
| Seed, joiner | the node that owns the Mnesia schema, and one that copies it |
