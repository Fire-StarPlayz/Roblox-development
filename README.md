# Roblox Development

Luau source for two places in the **Pushy Penguins** experience.

| Folder | Place | Scripts |
| --- | --- | --- |
| `PushyPenguins/` | Pushy Penguins, the village hub, Great Mountain climb, Penguin Rush races, boutique | 105 |
| `AvalancheRush/` | Avalanche Rush, multiplayer downhill belly-slide racing | 72 |

## Layout

Each folder mirrors the place's Explorer tree (`ReplicatedStorage/...`, `ServerScriptService/...` and so on). File names follow the Rojo convention:

- `Name.server.luau` is a server `Script`
- `Name.client.luau` is a `LocalScript`, or a `Script` with `RunContext = Client`
- `Name.luau` is a `ModuleScript`

When two scripts share a name in the same folder, the second gets a `_2` suffix.

## Source of truth

The live places in Roblox Studio are the source of truth. This repo is a snapshot exported from `.rbxlx` copies saved on 2026-12-19 (Avalanche Rush place version 39, Pushy Penguins place version 77). Models, terrain, UI layouts and other non-script content are not included.
