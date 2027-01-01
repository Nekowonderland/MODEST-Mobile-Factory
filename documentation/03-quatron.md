# Energy and Quatron

[Overview](README.md) | previous: [Levels](02-levels.md) | next: [Data Network](04-data-network.md)

The mod uses two kinds of energy that never mix: normal **electricity** for machines, and **Quatron** for everything dimensional.

## What Quatron is

Quatron has an **amount** and a **purity** (level 1 to 20). The purity is what makes it interesting: with a higher one everything gets cheaper and faster.

| Purity | Running costs of the Data Network | Bandwidth | Resources Collector, max. |
|---|---|---|---|
| 1 | 100 % | 100 % | 60 ore/s |
| 5 | 32 % | 120 % | 405 ore/s |
| 10 | 20 % | 145 % | 1,140 ore/s |
| 20 | 12 % | 195 % | 4,080 ore/s |

## Making it

<img src="images/DimensionalPlant.png" height="140" alt="Dimensional Plant"> <img src="images/QuatronReactor.png" height="140" alt="Quatron Reactor">

1. **Dimensional Plant**: 1,000 Dimensional Fluid + 50 Oxygen make 1,000 Liquid Quatron 1. Oxygen comes from *Water Electrolysis*.
2. **Purify it**: every further level takes the 1,000 of the level before, adds something, and gives back 1,000. So the amount stays the same. Level 2 needs hydrogen and stone, the highest ones substances like Hydroxyclorodin and Nanopore Silicon.
3. **Quatron Reactor**: 1 Liquid Quatron becomes 1 Quatron with the purity of the liquid, up to 1,000 per second.

Alternatively 1,000 Liquid Quatron fit into a **Quatron cell**. It is also an excellent fuel: 5 MJ at level 1, 246 MJ at level 20.

## Moving and storing it

| | Quatron Cube | Quatron Laser |
|---|---|---|
| MK1 | 2,000 | 200/s |
| MK2 | 15,000 | 1,500/s |
| MK3 | 50,000 | 5,000/s |

- The **reactor** gives to cubes and lasers right next to it.
- **Cubes** even out with neighbors that hold less.
- A **laser** stands against a cube and shoots at the building in front: cube, laser, Access Point, or the Mobile Factory itself.
- The **lasers of the Mobile Factory** fetch Quatron from buildings around the vehicle into the Internal Quatron Cube (1,000,000).
- **Tesseract Quatron Cubes** share one pool, wherever they stand.

Inside, the terminals bring Quatron from the Internal Quatron Cube to the hubs, and the ports in the Control Room supply the Access Points coupled to them. So in a running factory you only have to keep this one cube filled.

> **Do not mix purities carelessly.** Poor Quatron in a cube with pure Quatron lowers the purity of all of it.

## Who uses Quatron

| | Cost at purity 1 |
|---|---|
| Access Point, hub | 15/s, small ones 5/s, plus 0.5/s for every used channel |
| Devices of the network | upkeep, mostly 0.5/s, plus 0.05 for every item |
| [Dimensional Anchor](02-levels.md#dimensional-anchor) | size of your levels |
| [Resources Collector](06-resources.md#resources-collector) | 9/s per purity level |
| [Dimensional Radar](07-defense-and-exploration.md#dimensional-radar) | 2/s and more, plus 20 per new chunk |
| Jump to another surface | 1,000 |

The research *Pocket Stabilization* lowers the costs of the devices by up to 60 %.

## Electricity

Normal power plants work as usual, the best place for them is the Energy Deck. All levels share one electric network. The mod adds:

<img src="images/EnergyCubeMK1.png" height="110" alt="Energy Cube MK1"> <img src="images/EnergyLaser1.png" height="60" alt="Energy Laser MK1"> <img src="images/EnergyDispenser.png" height="160" alt="Energy Dispenser">

- **Energy Cubes** (2, 15 and 50 MJ) and **Energy Lasers** (0.2, 1.5 and 5 MJ/s) work like their Quatron counterparts.
- The **Energy Dispenser** supplies an area of 128×128 tiles without wires, when a cube or laser charges it.
- The **Internal Energy Cube** is the battery of the Mobile Factory. On the road the inside lives from it and the Energy Deck.
- **Tesseract Energy Cubes** share one pool.
