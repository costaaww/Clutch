# Skinforge

310 cosmetic skins for FiveM: 62 GTA V guns, 5 skins each (Common, Uncommon, Rare, Epic, Legendary), with an in-game wardrobe.

Skins are drawn over the player's normal gun. Damage, recoil, ammo and inventory do not change, so it works beside ox_inventory, qb-core, ESX or no framework.

## Install

1. Copy the `skinforge` folder into your server's `resources` folder.
2. Add `ensure skinforge` to `server.cfg`.
3. Restart the server. Open the wardrobe with `/skins` or F7.

Use a current FiveM server build. The models are for FiveM / GTA V Legacy, not the Enhanced edition.

## First check in game

Hold a pistol, a rifle and a bullpup, pick a skin for each, and look at the hand on the grip. If a skin sits slightly off:

1. Give yourself access: `add_ace group.admin skinforge.admin allow`
2. Type `/skintune`, then move the skin with the arrow keys and Page Up / Page Down.
3. Copy the numbers on screen into `Config.OffsetFor` (one gun) or `Config.Offset` (all guns) in `config.lua`.

If the normal gun pokes through, set `Config.HideMode = 'alpha'`.

## Who can use what

`Config.Unlock` in `config.lua`:

- `'free'`: everyone can use everything (default)
- `'ace'`: one permission per rarity, for example `add_ace group.vip skinforge.legendary allow`
- `'owned'`: players need each skin granted

Commands for admins (or the server console):

    /giveskin <player id> all
    /giveskin <player id> ember
    /giveskin <player id> WEAPON_PISTOL:gala
    /takeskin <player id> ember

From another server script, such as a shop:

    exports.skinforge:GrantSkin(source, 'WEAPON_PISTOL:gala')
    exports.skinforge:RevokeSkin(source, 'ember')
    exports.skinforge:HasSkin(source, 'WEAPON_PISTOL', 'gala')

To open the wardrobe only at a shop, set `Config.Command = false` and call `exports.skinforge:OpenWardrobe()` from a client script.

The server checks every choice, so players cannot equip a locked skin by editing their client.

## Themes

| Key | Name | Rarity | Moves |
|---|---|---|---|
| field | Field Worn | Common | |
| heirloom | Heirloom | Common | |
| rally | Rally Sport | Uncommon | glow, exhaust |
| crew | Site Crew | Uncommon | glow, beacon |
| sunken | Sunken | Rare | glow, fish, mist |
| coin | Insert Coin | Rare | screen, coin |
| boiler | Boiler Works | Epic | glow, gears, steam |
| cryo | Cryo Lab | Epic | glow, fan, cold air |
| ossuary | Ossuary | Epic | glow, wisps, green smoke |
| gala | Winter Gala | Legendary | lights, star, white mist |
| sugar | Sugar Rush | Legendary | glow, lolly, pink mist |
| ember | Emberforge | Legendary | lava body, runes, smoke |

## Known limits

- The magazine is part of the skin, so it stays still during a reload.
- Muzzle flash comes from the normal gun's barrel, so it can start slightly off on skins with a longer or shorter barrel.
- Attachments stay active but are hidden under the skin.
- Not included: RPG, minigun, homing launcher, railgun, ray guns, melee and thrown weapons.

## Change things

- Skin names: `data/skins.lua`
- Textures: open `stream/vgt_<theme>.ytd` in OpenIV or CodeWalker. One file covers every gun in that theme.
- Moving textures: replace `html/fx/<theme>_g.webm` (256 x 256, looping VP8).
- Smoke: `Config.Fx` in `config.lua`
