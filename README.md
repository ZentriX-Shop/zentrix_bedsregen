# ZentriX Beds Regen

Free, open-source bed system for FiveM. Players place beds (camp bed, sleeping bag, mattress, hospital bed...) and lie down on them to slowly recover health. Made for survival servers, but works for hospital RP or base decoration too.

By [ZentriX Shop](https://zentrix-shop.com/) · [Discord](https://discord.gg/76YY4qTrHv)

## Features

- Health regeneration while lying down, with configurable rate and health cap
- Place beds with a ghost preview (rotate with Q/E, confirm with ENTER)
- Beds saved in the database, synced between players, only one player per bed
- Use beds as **items** (ESX, QBCore, QBX, ox_core) or via a **command** (works without a framework)
- Map beds of the configured models (e.g. hospital beds) can be used too (toggle in config)
- Owner-only pick up, admin override by ace, max beds per player
- `ox_target` and `qb-target` support
- Translations: English, Brazilian Portuguese, Portuguese, Spanish
- No external requests from the UI (no CDN, no web fonts)

## Requirements

- [ox_lib](https://github.com/overextended/ox_lib)
- [oxmysql](https://github.com/overextended/oxmysql)
- [ox_target](https://github.com/overextended/ox_target) **or** [qb-target](https://github.com/qbcore-framework/qb-target)
- For items: ESX, QBCore, QBX (with ox_inventory) or ox_core (with ox_inventory)

## Installation

1. Put the `zentrix_bedsregen` folder in your `resources`.
2. Add `ensure zentrix_bedsregen` to your `server.cfg`, **after** ox_lib, oxmysql, your framework and your target resource.
3. The `zentrix_beds` table is created automatically on the first start (see `zentrix_beds.sql`).
4. If you use items, create one item per bed (names below). Set `Config.BedUsage.item.enabled = false` if you only want the command.
5. Optional: let admins pick up any bed with `add_ace group.admin zentrix_bedsregen.admin allow`.

Language follows ox_lib: `setr ox:locale "pt-br"` (or `en`, `pt`, `es`).

### Item names

| Model | Item |
| --- | --- |
| `imp_prop_impexp_campbed_01` | `campbed` |
| `prop_skid_sleepbag_1` | `sleepbag` |
| `prop_rub_matress_04` | `matress` |
| `v_res_tre_bed1_messy` | `doublebed` |
| `v_med_bed2` | `medbed` |

### ox_inventory (`ox_inventory/data/items.lua`), ESX / QBX

```lua
['campbed'] = { label = 'Camp bed', weight = 3000, stack = false, close = true },
['sleepbag'] = { label = 'Sleeping bag', weight = 1500, stack = false, close = true },
['matress'] = { label = 'Mattress', weight = 3000, stack = false, close = true },
['doublebed'] = { label = 'Double bed', weight = 10000, stack = false, close = true },
['medbed'] = { label = 'Medical bed', weight = 10000, stack = false, close = true },
```

### ox_core

ox_core has no "register usable item" function, so the item calls the script export. Same as above plus `server`:

```lua
['campbed'] = {
    label = 'Camp bed', weight = 3000, stack = false, close = true,
    server = { export = 'zentrix_bedsregen.useBed' }
},
```

### QBCore (`qb-core/shared/items.lua`)

```lua
campbed = { name = 'campbed', label = 'Camp bed', weight = 3000, type = 'item', image = 'campbed.png', unique = true, useable = true, shouldClose = true, description = 'Place it and lie down to recover' },
-- same for sleepbag, matress, doublebed, medbed
```

### ESX without ox_inventory

```sql
INSERT INTO `items` (`name`, `label`, `weight`) VALUES
    ('campbed', 'Camp bed', 3), ('sleepbag', 'Sleeping bag', 1), ('matress', 'Mattress', 3),
    ('doublebed', 'Double bed', 10), ('medbed', 'Medical bed', 10);
```

Item images are not included.

## Configuration

Everything is in `config.lua`, commented. The main options:

| Option | Default | What it does |
| --- | --- | --- |
| `Config.BedUsage.item` | enabled, gives item back | Beds as usable items |
| `Config.BedUsage.command` | disabled | `/bed <name>`, optional ace and item requirement |
| `Config.Beds` | 5 GTA props | Models, names and ped offset. Any prop can be added |
| `Config.AllowWorldBeds` | `true` | Map beds of these models can be used |
| `Config.Placement.maxBedsPerPlayer` | `5` | `0` = unlimited |
| `Config.PickUp.ownerOnly` | `true` | Only the owner (or an admin) picks up a bed |
| `Config.RegenRate` / `Config.RegenTargetHealth` | `1` / `180` | HP per second and where regen stops |

Notifications and the progress bar use ox_lib and can be changed in `client/main_editable.lua`.

### Exports (client)

```lua
exports.zentrix_bedsregen:isLyingInBed() -- boolean
exports.zentrix_bedsregen:isBedInUse(entity) -- boolean
```

## Security and limits

What the server checks:

- Placement: the position sent by the client must be near the player; the item is removed only **after** a valid placement, so dropping it while placing creates nothing; bed limit per player.
- Pick up: the bed must exist, be free, be near the player and belong to them (unless `ownerOnly = false` or the player has the admin ace). The bed is removed **before** the item is returned, so a crash can lose one bed but can't duplicate it. If the inventory is full, the bed stays.
- Lying down: only one player per bed, decided by the server; the player must be near the bed.
- A bed placed with the command without `requiresItem` never gives an item back, so the command can't be used to create items.
- The owner identifier (license) never leaves the server.

What it does **not** cover:

- Health regeneration runs on the client (`SetEntityHealth`), like most health scripts. A cheater with an executor can set their own health anyway; this script doesn't add or remove that risk.
- The server only checks distance for map beds (it doesn't know where map props are), so a modified client can mark a "map bed" near itself as occupied. It only affects occupancy, nothing is created.
- There is no rate limit on placing/picking up beyond the per-player bed limit.

## Compatibility notes

- **Tested in-game:** ESX Legacy 1.12.3 + ox_inventory 2.43.5 + ox_target 1.17.1 + ox_lib 3.32.3.
- **Not tested in-game yet:** QBCore, QBX, ox_core, qb-target and standalone (command mode). Their code follows each framework's API, but expect rough edges; please report issues on [Discord](https://discord.gg/76YY4qTrHv).
- Built for OneSync servers (uses server-side ped coordinates).
- ox_core support uses the ox_inventory item export path described above.
- Beds are local props on each client (not networked entities), created within 150 m of the player.

## License

MIT, see [LICENSE](LICENSE).
