# Getting started

[Overview](README.md) | previous: [Installation](00-installation.md) | next: [Levels](02-levels.md)

## What you have at the beginning

With the default settings every new player gets a **Mobile Factory** and 300 Dimensional Tiles. The first research, *Beginning*, is already done.

<img src="../graphics/mobile-factory/tank.png" height="64" alt="Mobile Factory">

1. **Place the Mobile Factory** and walk up to it: touching it takes you inside. A button in the window of the mod switches this off and on.
2. **Leave it** over the center of the Factory Floor, or with the button in the window of the mod.
3. Inside, click the **Mobile Factory Terminal** to go to the other levels. The Energy Deck is there from the start, others need research.

It starts with a battery that is half full (1.5 GJ).

## Dimensional Ore

Besides the normal ores there is **Dimensional Ore**, the base of everything in this mod, and springs of **Dimensional Fluid**. With Space Age both also appear on the other planets, but less of them.

```mermaid
graph LR
  Ore[Dimensional Ore] --> Sample[Dimensional Samples]
  Ore --> Frame[Machine Frames]
  Ore --> Plate[Dimensional Plate]
  Plate --> Wire[Dimensional Wire] --> Circuit[Dimensional Circuit]
  Fluid[Dimensional Fluid] --> Crystal[Dimensional Crystal]
  Circuit --> CC[Crystallized Circuit]
  Crystal --> CC
  Fluid --> Quatron[Liquid Quatron]
```

| Product | How |
|---|---|
| 3 Dimensional Samples | 1 Dimensional Ore, by hand |
| Machine Frame | 7 Dimensional Ore |
| Dimensional Plate | 2 Dimensional Ore in a Dimensional Furnace |
| Dimensional Circuit | 1 plate + 3 wires |
| Dimensional Crystal | 300 Dimensional Fluid in a Crystallizer, 60 s |

## Research

The mod has its own science: **Dimensional Samples**, later also **Dimensional Crystals**, in the **Dimensional Analyzer** (5 Machine Frames). You need no normal science packs for most of it.

A good order:

| Step | Research | What it gives you |
|---|---|---|
| 1 | Dimensional Smelting | Dimensional Furnace and plates |
| 2 | Dimensional Electronic | Dimensional Circuits |
| 3 | Deployment | Exchange items, fluids and power with the outside |
| 4 | Electricity and Quatron Drain | The vehicle charges itself from buildings around it |
| 5 | Control Center | The Control Room, later the home of your storage |
| 6 | Dimensional Fluid Crystallization | Crystallizer, crystals, better circuits |
| 7 | Matter manipulation | Dimensional Plant: chemistry |
| 8 | Quatron creation, then Quatron Logistic | The energy of the Data Network |
| 9 | Matter Serialization | Network cables, Access Points, Matter Interactor, Data Storage |
| 10 | Deep Storage, Fluid Serialization, Constructible areas | Real storage in the Control Room |
| 11 | Data Assembler | Production straight out of the network |

Steps 1 to 5 need only samples. From step 6 on, build up a steady supply of Dimensional Crystals: nearly every later research and advanced building needs them.

## Your first Data Network

Once Matter Serialization is done:

1. Fill the **Internal Quatron Cube** of the Mobile Factory, see [Energy and Quatron](03-quatron.md).
2. On the Factory Floor put a **Copper connection cable** directly against the terminal. It has 4 channels for devices of its own, you need no Access Point.
3. Put a **Matter Interactor** against the cable. Insert items, choose "send to the network".
4. The items are now in the internal inventory. Another Matter Interactor can take them out on any other spot of the network.

When 4 devices are not enough, continue with [hubs and the backbone](04-data-network.md#hubs-inside-access-points-outside).

## Growing

- Lay **Dimensional Tiles** to enlarge the Factory Floor. The size of the Control Room and the Gun Deck comes from research instead.
- Two constructible areas in the Control Room give room for storages and ports.
- With Space Age, every planet can give you [a floor of its own](02-levels.md#planet-floors).
