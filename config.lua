Config = {}

-- Framework used for items. Leave name empty to auto-detect (es_extended, qbx_core, qb-core, ox_core).
-- Use name = "STANDALONE" to run without a framework (only the command mode without items works then).
Config.Framework = {
    name = "", -- "ESX" | "QB" | "QBX" | "OX" | "STANDALONE" | "" (auto)
    core = "", -- resource name of the framework core, empty = default name
}

Config.SaveBedsInDb = true -- Disable if you don't want beds to be saved in the database (they disappear on restart)

Config.BedUsage = {
    item = { enabled = true, giveItemBackWhenPickUp = true }, -- Beds as usable items (needs a framework)
    command = {                                               -- Beds via command (works without a framework)
        enabled = false,
        command = "bed",                                      -- /bed <bed name>
        acePermission = false,                                -- e.g. "zentrix_bedsregen.command" to restrict the command, false = everyone
        requiresItem = false,                                 -- Needs a framework to check the player inventory
        giveItemBackWhenPickUp = false                        -- Only applies when requiresItem = true (no free items)
    },
}

---@type table<integer, { name: string, offset?: vector4 }>
Config.Beds = {
    --[[
        [`bed_model`] = {
            name = "bed_name", -- Used by the command and as item name. With items, remember to create the item in your inventory
            offset = vector4(0.0, 0.0, 0.0, 0.0) -- Offset (x, y, z, heading) to position the ped on the bed
        },
    ]]
    [`v_res_tre_bed1_messy`] = {
        name = "doublebed",
        offset = vector4(0.0, 0.0, 0.65, 0.0)
    },
    [`v_med_bed2`] = {
        name = "medbed",
        offset = vector4(0.0, 0.0, 0.4, 0.0)
    },
    [`imp_prop_impexp_campbed_01`] = {
        name = "campbed",
        offset = vector4(0.0, 0.0, 0.75, -90.0)
    },
    [`prop_skid_sleepbag_1`] = {
        name = "sleepbag",
        offset = vector4(0.0, 0.0, 0.0, 90.0)
    },
    [`prop_rub_matress_04`] = {
        name = "matress",
        offset = vector4(0.0, 0.0, 0.1, -90.0)
    },
}

-- Let players lie down on beds of the models above that are part of the map (e.g. hospital beds)
Config.AllowWorldBeds = true

Config.Placement = {
    maxDistance = 5.0,   -- Max distance (meters) between the player and the bed being placed
    maxBedsPerPlayer = 5 -- Max beds a player can have placed at the same time, 0 = unlimited
}

Config.PickUp = {
    ownerOnly = true -- Only the player who placed the bed can pick it up (admins with the ace below can pick up any)
    -- Admin ace: add_ace group.admin zentrix_bedsregen.admin allow
}

Config.InteractDistance = 3.0 -- Max distance (meters) to lie down or pick up a bed, checked on the server

Config.ScenarioName = "WORLD_HUMAN_SUNBATHE_BACK"
Config.RegenRate = 1           -- HP regenerated every second
Config.RegenTargetHealth = 180 -- Health where regen stops (range: 100 to 200)

-- https://docs.fivem.net/docs/game-references/controls/#controls
Config.CancelKey = 73       -- Get out of bed / cancel placement
Config.CancelKeyLabel = "X" -- Label shown on screen for the key above
