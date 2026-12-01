> [!WARNING]
> **Kora Framework is in alpha and actively being developed.**
>
> This resource is a work in progress. Features may be incomplete or unstable,
> and APIs, configuration, and behavior may change. It is not ready for production use.
>
> **Help shape Kora:** try it out, share feedback, report bugs through this
> repository’s Issues, and contribute improvements through pull requests.

# kora_admin

A command-driven admin menu for the Kora framework. Every privileged action is a command registered through `kora_lib`'s `Kora.commands`; the `/admin` menu builds the same command string and runs it, so typed, clicked and Discord-dispatched actions share one permission check, handler and audit entry.

## Features

- `/admin` menu (default key `F7`) with Players, Reports, My Tools, Server and Developer Tools workspaces.
- Ranked tiers (`support`, `moderator`, `admin`, `owner`) resolved from ACEs and optional Discord roles.
- Moderation and persistent bans (warn, kick, freeze, revive, god mode, online/offline bans).
- Teleport, noclip and spectate; player reports with live staff chat.
- Economy, inventory, job/gang and vehicle management; world control (announcements, weather and clock, delegated to `kora_weathersync` when running).
- Developer tools (entity picker, placement/zone creators), optional Medal clips and signed Discord slash-command administration.
- Durable audit log in the `admin_logs` table (`/adminlog`).

Full documentation: [.workspace/docs/](.workspace/docs/index.md).

## Requirements

`kora_lib`, `kora_core`, `kora_sql`, `kora_vehiclekeys`.

## Installation

1. Install with the [Kora installer](https://github.com/KoraFiveM/kora-installer) or the [txAdmin recipe](https://github.com/KoraFiveM/txAdminRecipe) (the normal path), or copy this folder into your `resources` directory.
2. Start the requirements first (`kora_lib`, `kora_sql`, `kora_core`, `kora_vehiclekeys`), then `ensure kora_admin`.
3. Grant admin ACEs as described in [.workspace/docs/installation.md](.workspace/docs/installation.md).

## Configuration

`config.lua` and `server/config.lua`; every option is listed in [.workspace/docs/configuration.md](.workspace/docs/configuration.md). Debug output is off by default.

## Commands

See [.workspace/docs/commands.md](.workspace/docs/commands.md) for every command with arguments, tiers and audit names.

## Licence

GPL-3.0, see [LICENSE](LICENSE).
