# pHook for Deadline (Matcha External Use Only)

:D

## Use

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/puredevboss/pHook-for-Deadline/main/main.lua?"..tick()))()
```

The `?"..tick()` bypasses Roblox's `HttpGet` cache so every run pulls the current build. Without it, Roblox serves the first version of the URL it saw that session.

Or paste `main.lua` directly into Matcha.

## Controls

All in Matcha's **pHook for Deadline** tab:

- **ESP enabled** — master toggle
- **Skeleton** / **Box** / **Head circle** 
- **Bullet tracers** — spawns a world-space line from an approximated barrel position to where your ray lands. Both endpoints are 3D points so tracers linger in the world as you move/turn.
- **Color** — recolors every everything.
- **Rescan teammates now** — wipes and rematches the teammate cache immediately (otherwise auto rescans every 5s)

## How it filters teammates

The game renders a small diamond + username over teammates (a React-mounted ScreenGui in PlayerGui). Each Frame in that SG is named after a player. The script locates that SG, matches each visible tag's on-screen position to the nearest character's projected torso, and caches `charAddr -> username`. Teammates get skipped; everyone else gets drawn.

Teammate cache is wiped every 5 s so missed matches get re-tried.

## Known

- Server does not expose enemy health to the client — no health bars.
- Enemy usernames are not resolvable client-side. Char model names are randomized UserIds that don't match any real player, and `Player.Character` is nil for everyone. The teammate tag cross-reference only works because the game explicitly sends that mapping to allies.

## Anti-tamper notice

This script contains defensive watermarks to keep attribution visible. Modifying or removing the author watermark, the credit lines, or the UI brand section will degrade or disable features. No data is collected. No network calls are made beyond the loadstring fetch itself. Review the source freely — this is copy protection, not obfuscation.
