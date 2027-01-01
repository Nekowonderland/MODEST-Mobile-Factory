# Levels, vehicle and anchor

[Overview](README.md) | previous: [Getting started](01-getting-started.md) | next: [Energy and Quatron](03-quatron.md)

## The levels

| Level | For | Available |
|---|---|---|
| **Factory Floor** | Production. Enlarged with Dimensional Tiles | from the start |
| **Energy Deck** | Power plants and batteries, free to build | from the start |
| **Control Room** | Storage, ports, radar, Jump Drive | research *Control Center* |
| **Gun Deck** | Turrets | research *Gun Deck* |
| **Planet floors** | Production with the properties of another planet | research *Pocket Fold* per planet |

Your pollution does not stay inside: it is released where the Mobile Factory stands.

## Terminal

<img src="images/MFTerminal.png" height="130" alt="Mobile Factory Terminal">

Every level has exactly one **Mobile Factory Terminal**. All terminals belong together:

- **Power**: electricity produced on one level is available on all levels. An electric pole close by connects to the terminal by itself.
- **Circuit network**: red and green signals reach every level.
- **Data**: the terminal always has access to the pool, and offers 4 channels directly.
- **Travel**: click it and choose a level. This is the only way between the levels. The portal to the outside is the center of the Factory Floor.

After the research *Network Explorer* the window can also show the whole inventory of the network. A terminal can be picked up and moved, but only within its level.

## Vehicles

| Vehicle | Strength | Equipment grid |
|---|---|---|
| Base Mobile Factory | solid, 2,500 health | 30×30 |
| Mobile Factory GT | light and fast | 4×4 |
| Hovering Factory | drives over buildings and water, slow | 12×12 |

Into the grid go shields and the **laser modules** (research *Mobile Factory Laser Modules*): Power = +2 tiles range each, Focus = one more laser each, Efficiency = more per laser.

The vehicle has lasers that work on buildings around it (10 tiles without modules). Each kind has a switch in the window of the mod:

| Laser | Research | Does |
|---|---|---|
| Energy and Quatron | Electricity and Quatron Drain (Quatron also needs Quatron Logistic) | charges the internal cubes, or the other way round |
| Fluid | Fluid Drain | takes fluids into a Deep Tank |
| Logistic | Logistic Laser | empties chests into the network |
| Build, Deconstruction | Construction Lasers | see [building lasers](07-defense-and-exploration.md#build-laser-and-deconstruction-laser) |

## Deployment

The research *Deployment* connects inside and outside without a network. Open the configuration, choose for every slot a **Dimensional Belt, Pipe or Pole**, then deploy. Further research opens more slots and faster parts. Driving off ends the deployment.

## Jump Drive

Save locations and jump back to them. Every tile of distance costs 1 charge, the drive holds 500 and gains 1 per second. Each **Jump Charger** in the Control Room adds 150 capacity and 1 charge per second.

A jump to another surface costs 1,000 Quatron on top.

## Planet floors

Recipes of Space Age often need the gravity or pressure of their planet. The Mobile Factory can take these properties along:

1. Research *Pocket Fold* for the planet.
2. Drive the Mobile Factory to this planet.
3. Click a terminal and choose *Fold*.

| Planet | Price |
|---|---|
| Vulcanus | 200 calcite, 200 coal, 50 Dimensional Crystals |
| Fulgora | 400 scrap, 50 Dimensional Crystals |
| Gleba | 200 stone, 100 wood, 50 Dimensional Crystals |
| Aquilo | 200 ice, 50 Dimensional Crystals |
| planets of other mods | 100 Dimensional Crystals |

The new floor starts with 20×20 tiles and keeps the properties of the planet forever, wherever you drive. It is enlarged only with the tile of its planet. Only the properties come along, **no resources**: lava or ore still have to be fetched.

## Dimensional Anchor

<img src="images/MFDimensionalAnchor.png" height="170" alt="Dimensional Anchor">

The anchor appears in the Control Room after its research. From then on the levels **cost upkeep**, and can be folded to rest. This research is your choice: without it the levels are free.

- **Price**: 2 units per second for every level plus 1 for every 1,000 tiles of floor.
- **Paid with** Quatron from the Internal Quatron Cube: 3 units each at purity 1, up to 10 at purity 20. Dimensional Crystals in the anchor are the emergency supply, 1,000 units each.
- **Rest**: a level at rest costs a tenth. Everything on it stands still and nobody can enter, but nothing is lost. Factory Floor and Control Room never rest.

If the supply runs out, nothing is destroyed:

| When | What happens |
|---|---|
| buffer nearly empty | warning |
| empty | half the bandwidth, machines at half speed, no jumping |
| after 60 s | the outer areas of Factory Floor, Gun Deck and planet floors fold together |
| after 120 s | the levels go to rest one after another, the least important first |

As soon as there is supply again, everything unfolds step by step. The order of the levels is set in the window of the anchor.
