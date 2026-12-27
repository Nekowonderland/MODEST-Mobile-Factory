# Feature: Gun Deck Dimension

## Core Idea

Add a new dimension ("Gun Deck") that represents the roof/top of the Mobile Factory tank.
The player can enter this surface and place turrets at designated mount positions.
These turrets are "installed" on the tank and defend it in the main world while it is stationary.

The Gun Deck surface is unlocked through research, like other Mobile Factory dimensions.

---

## Implementation Plan

### 1. New Surface – `gunDeck_<playerName>`

- Small fixed-size surface (~16×16 tiles), similar to the Control Center surface (`ccS`)
- Layout: flat "roof" tiles with a fixed number of marked turret slots (e.g. 6 mount positions)
- Mount slots are visually distinct tiles (e.g. `BuildTile`-style with a different tint)
- Player enters via a button/shortcut in the Mobile Factory GUI

### 2. Turret Registration (`on_built_entity` / `on_player_mined_entity`)

- When a turret is placed on the Gun Deck surface, store it in `storage`:
  ```lua
  storage.MFTable[playerName].gunDeck.turrets[id] = {
      type        = entity.name,
      relX        = entity.position.x - deckCenter.x,
      relY        = entity.position.y - deckCenter.y,
      cooldown    = 0,
      deckEntity  = entity  -- reference to the entity on the Gun Deck surface
  }
  ```
- When a turret is removed, delete the entry.

### 3. Combat Loop (Scripted Projectile System)

Every N ticks (when the tank is **stationary**: `MF.ent.speed == 0`):

1. Find all enemies within range of `MF.ent.position` on the main surface.
2. For each registered turret, check:
   - Is there an enemy in range? (range derived from turret prototype)
   - Is the cooldown elapsed?
   - Does the Gun Deck turret entity have ammo?
3. If all checks pass:
   - Consume one ammo item from the deck turret's inventory.
   - Create the projectile directly on the main surface:
     ```lua
     MF.ent.surface.create_entity{
         name     = resolveProjectile(turret.type),
         position = MF.ent.position,
         target   = enemy,
         speed    = projectileSpeed,
         force    = "player"
     }
     ```
   - Reset the turret's cooldown.

### 4. Movement Handling

When `MF.ent.speed ~= 0`:
- Suspend all turret combat (no projectiles fired).
- Optionally hide the visual overlays on the tank (see §5).
- This mirrors the existing "repack when moving" logic at `mobile-factory.lua:273`.

When the tank stops again, turrets resume automatically on the next update tick.

### 5. Visual Overlays on the Tank (Optional)

Use `rendering.draw_sprite()` to draw small gun icons on `MF.ent` for each mounted turret,
offset by the stored `relX`/`relY` values. These are purely cosmetic and are cleared/redrawn
when the turret loadout changes or the tank moves.

### 6. Research Gate

Add a technology `mobile-factory-gun-deck` that:
- Unlocks access to the Gun Deck surface.
- Registers via `_MFResearches` / `checkTechnologies()`, consistent with other MF tech.

---

## Problems & Limitations

### Turrets Cannot Move
Factorio turret entities are static and **cannot be teleported**. Any approach using real
shadow-entities on the main surface would require destroy-and-recreate every tick the tank
moves, which is expensive and resets the turret's aim and ammo state. The scripted projectile
system avoids this entirely.

### Projectile Name Mapping
Factorio does not expose a direct API to get the projectile a turret fires.
A lookup table mapping `turret name → projectile name + speed + range` must be maintained manually
for every supported turret type (gun-turret, laser-turret, flamethrower-turret, etc.).

### Ammo Type for Laser / Flamethrower Turrets
Laser turrets consume energy, not items. Flamethrower turrets consume fluid.
These cases need special handling in the combat loop (check energy buffer / fluid inventory
of a corresponding internal source rather than an item stack).

### Turret Targeting Logic
The native turret AI is not available in script. A simplified targeting model must be
implemented: closest enemy, lowest health, or random. This will not perfectly replicate
vanilla turret behavior but is sufficient for gameplay purposes.

### Performance
Scanning for enemies and iterating over all mounted turrets every N ticks can be costly
if many MF instances exist. Use a reasonable tick interval (e.g. every 15–30 ticks) and
bail out early when the tank is moving or no enemies are nearby.

### Multiplayer
Each player has their own Gun Deck surface (already the pattern in this mod). Combat is
triggered from the owning player's MF update loop, so no cross-player conflicts are expected.

---

## Open Questions

- How many mount slots should the Gun Deck have? (Suggestion: start with 6, unlock more via tech tiers)
- Should the Gun Deck turrets require power from the MF internal energy system?
- Should turrets auto-retract (disappear from deck) when the tank moves, or just stop firing?
- Which vanilla turret types are in scope for v1? (Suggestion: gun-turret + laser-turret first)
