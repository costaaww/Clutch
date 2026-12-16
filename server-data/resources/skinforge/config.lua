Config = {}

-- Menu -----------------------------------------------------------------------
Config.Locale   = 'pt'        -- 'pt' or 'en'
Config.Command  = 'skins'     -- /skins opens the wardrobe
Config.Key      = 'F7'        -- default key (each player can rebind it); false = no key
-- To open it only at a shop or locker, set Command and Key to false and call
-- exports.skinforge:OpenWardrobe() from your target / interaction script.

-- Who can use which skin -----------------------------------------------------
--   'free'  : everyone can use every skin
--   'ace'   : each rarity needs an ace, e.g. add_ace group.vip skinforge.legendary allow
--   'owned' : players need the skin granted (command /giveskin or the exports in README)
Config.Unlock = 'free'
Config.AlwaysFree = { Common = true }   -- used by 'ace' and 'owned'
Config.AdminAce = 'skinforge.admin'     -- who can use /giveskin and /takeskin

-- Effects --------------------------------------------------------------------
Config.AnimatedGlow = true    -- moving textures
Config.MovingParts  = true    -- gears, beacons, fans, fish, stars...
Config.Smoke        = true    -- steam, smoke, frost, mist
Config.CastLight    = true    -- soft coloured light, Rare and above
Config.Range        = 35.0    -- metres: other players' skins show inside this
Config.MaxAnimated  = 4       -- different animated themes running at once

-- How the normal gun is hidden under the skin: 'visible' or 'alpha'.
-- If you ever see the normal gun poking through, try the other one.
Config.HideMode = 'visible'

-- Nudge, in metres { x forward, y left, z up }. Use /skintune in game to find values
-- (needs Config.AdminAce), then paste them here.
Config.Offset    = { x = 0.0, y = 0.0, z = 0.0 }                 -- every gun
Config.OffsetFor = { --[[ WEAPON_PISTOL = { x = 0.002, y = 0.0, z = 0.0 }, ]] }

Config.Rarity = {
    Common    = { color = '#b9bec7', order = 1 },
    Uncommon  = { color = '#58d878', order = 2 },
    Rare      = { color = '#5b9dff', order = 3 },
    Epic      = { color = '#bd7bff', order = 4 },
    Legendary = { color = '#ffb938', order = 5 },
}

-- Smoke looks. asset / effect are GTA particle names, so you can swap in any you like.
Config.Fx = {
    steam   = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 1.5, color = { 235, 235, 235 }, alpha = 0.9 },
    smoke   = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 1.7, color = { 70, 62, 58 },    alpha = 1.0 },
    exhaust = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 0.9, color = { 130, 135, 145 }, alpha = 0.6 },
    cold    = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 1.2, color = { 170, 225, 255 }, alpha = 0.8 },
    mist    = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 1.0, color = { 90, 200, 190 },  alpha = 0.6 },
    ghost   = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 1.3, color = { 110, 255, 180 }, alpha = 0.9 },
    snow    = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 0.9, color = { 255, 255, 255 }, alpha = 0.6 },
    sparkle = { asset = 'core', effect = 'ent_anim_cig_smoke', scale = 0.9, color = { 255, 170, 215 }, alpha = 0.6 },
}
