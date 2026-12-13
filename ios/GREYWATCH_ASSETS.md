# Greywatch art credits

The PNGs listed here live in `KnightScrollApp/GameAssets`. Their creators made them available under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The same terms permit commercial use and redistribution. The Open Pixel Project offers multiple licenses, and this app uses its CC0 option. These credits cover the expansion art only. The existing knight, skeletons, scenery, HUD and Broken Console Bold retain their own provenance.

| Source and artist | Bundled files | Source selection |
| --- | --- | --- |
| [MiniWorld Sprites](https://opengameart.org/content/miniworld-sprites) by Shade | `Bridge.png`, `CyanShip.png`, `CyanMarket.png`, `CyanWorkshops.png`, `CyanKeep.png` | Original sheets from [MiniWorldSprites](https://opengameart.org/sites/default/files/miniworldsprites_1.zip), under `Miscellaneous` and `Buildings/Cyan`. |
| [OPP2017](https://opengameart.org/content/opp2017-sprites-characters-objects-effects) by the Open Pixel Project, published by Hapiel | `mara.png`, `ivo.png`, `nell.png`, `orren.png`, `ada.png`, `cart.png` | First frames from the [OPP sprite archive](https://opengameart.org/sites/default/files/opp2_sprites.zip). See the source mapping below. |
| [Pixel art castle tileset](https://opengameart.org/content/pixel-art-castle-tileset) by rubberduck | `castle.png` | [Part 3](https://opengameart.org/sites/default/files/castle_tileset_part3_0.png), including wooden beams, windows, gates and banners. |
| [Pixel 2D Dungeon Starter Pack](https://opengameart.org/content/pixel-2d-dungeon-starter-pack) by Necromancer | `torch.png`, `torch2.png` | Lit and unlit torches from [dungeon.zip](https://opengameart.org/sites/default/files/dungeon_1.zip). |
| [Weapon Slash – Effect](https://opengameart.org/content/weapon-slash-effect) by Cethiel | `arc01.png` through `arc06.png` | [Alternative 2 Blue](https://opengameart.org/sites/default/files/Alternative%202%20Blue.zip), sequence 1, files `Alternative_2_01.png` through `Alternative_2_06.png`. |
| [Gothicvania Magic Pack 9](https://opengameart.org/content/gothicvania-magic-pack-9) by Luis Zuno (ansimuz) | `spark.png` | [Magic Pack 9](https://opengameart.org/sites/default/files/magic_pack_9_files.zip), `spritesheets/spark.png`, seven 32 × 32 frames. |
| [Spark effect](https://opengameart.org/content/spark-effect) by kurohina | `glint.png` | [Original spark strip](https://opengameart.org/sites/default/files/spark_sprite_strip9_0.png), nine 32 × 32 frames. |

## Resident and cart frames

These six PNGs are lossless copies of the first displayed GIF frames under `opp2_sprites/sprites/`. The dimensions, transparent margins and pixel colors are preserved. The other sixteen PNGs in the table above are original source files, some with shorter filenames. The app selects and displays frames at runtime. The six standalone arcs serve as item or unlock icons. During combat and previews the blade palette applies only to the light and shaded trail on the two original strike frames. SweepMask uses source pixel coordinates to exclude the helmet, hand and outline. The original actor masks still control collisions.

| App name | Relative path |
| --- | --- |
| Mara | `humans/villagers/spr_village_npc_girl01_idle_anim.gif` |
| Ivo | `humans/villagers/spr_village_npc_tall01_idle_anim.gif` |
| Nell | `humans/villagers/spr_village_npc_girl03_idle_anim.gif` |
| Orren | `humans/villagers/spr_village_npc_short02_idle_anim.gif` |
| Ada | `humans/villagers/spr_village_npc_girl02_idle_anim.gif` |
| Cart | `misc/spr_obj_cart_str_complete_anim.gif` |

## New enemies and effects

Luis Zuno (ansimuz) published both packs on OpenGameArt under CC0. Each archive also includes `public-license.txt` confirming permission for commercial use. All seven PNG strips are byte-for-byte copies of the source files.

| Source | Original directory inside the pack | Included files |
| --- | --- | --- |
| [Gothicvania Patreon’s Collection](https://opengameart.org/content/gothicvania-patreons-collection) · [ZIP](https://opengameart.org/sites/default/files/%20gothicvania%20patreon%20collection.zip) | `Hell-Hound-Files/PNG/` | `hell-hound-idle.png`, `hell-hound-run.png`, `hell-hound-jump.png` |
| Gothicvania Patreon’s Collection | `Fire-Skull-Files/PNG/` | `fire-skull.png` |
| [GothicVania Church Pack](https://opengameart.org/content/gothicvania-church-pack) · [ZIP](https://opengameart.org/sites/default/files/gothicvania%20church%20files.zip) | `SPRITES/wizard/spritesheet/` | `wizard.png` |
| GothicVania Church Pack | `SPRITES/fx/fireball/fireball-spritesheet/` | `fireball.png` |
| GothicVania Church Pack | `SPRITES/fx/enemy-death/enemy-death-spritesheet/` | `enemy-death.png` |

Run `python3 ios/Tools/generate_actor_assets.py --check` from the repository root to verify all seven checksums and the actor masks. The renderer and simulation share the cell index, scale, facing and foot pivot for each pose. The mage idles on cells 0–4 and casts on 5–14. The shared burst uses cells 2–7. The hound’s leap uses a separate foot pivot per cell so the simulation controls its height.

## Sound effects

These seven WAVs in `KnightScrollApp/GameAssets` are unchanged recordings or samples from OpenGameArt, renamed for use in KnightScroll. Both sources use [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

- [3 Melee sounds](https://opengameart.org/content/3-melee-sounds) by remaxim, based on sounds by qubodup (Iwan Gabovitch). [Source archive](https://opengameart.org/sites/default/files/melee%20sounds.zip). The file `melee sounds/sword sound.wav` is bundled as `swish.wav`.
- [512 Sound Effects (8-bit style)](https://opengameart.org/content/512-sound-effects-8-bit-style) by Juhani Junkala (SubspaceAudio). [Source archive](https://opengameart.org/sites/default/files/The%20Essential%20Retro%20Video%20Game%20Sound%20Effects%20Collection%20%5B512%20sounds%5D.zip). The six paths below start in the collection’s `General Sounds` folder.

| Bundled file | Original file |
| --- | --- |
| `hit.wav` | `Simple Damage Sounds/sfx_damage_hit5.wav` |
| `hurt.wav` | `Negative Sounds/sfx_sounds_damage1.wav` |
| `guard.wav` | `Impacts/sfx_sounds_impact14.wav` |
| `loot.wav` | `Coins/sfx_coin_single2.wav` |
| `watchfire.wav` | `Fanfares/sfx_sounds_fanfare2.wav` |
| `magic.wav` | `Positive Sounds/sfx_sounds_powerup15.wav` |
