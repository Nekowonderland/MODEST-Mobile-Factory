# Resources

[Overview](README.md) | previous: [Production](05-production.md) | next: [Defense and exploration](07-defense-and-exploration.md)

There are three ways to get ore and oil, besides normal mining drills:

| Way | Good for |
|---|---|
| **Collect**: Resources Collector | emptying a whole area quickly, straight into the network |
| **Catch and release**: Resource Catcher | taking a field along and using it in the Mobile Factory with normal drills |
| **Catch and extract**: Extractor | taking fields along and mining them in one building |

## Resources Collector

<img src="images/ResourcesCollector.png" height="170" alt="Resources Collector">

It stands outside, is connected to the Data Network and collects all ore and fluids within 50 tiles. The speed depends on the **purity** of its Quatron:

| Purity | Ore per second, at most | Quatron per second |
|---|---|---|
| 1 | 60 | 9 |
| 5 | 405 | 45 |
| 10 | 1,140 | 90 |
| 20 | 4,080 | 180 |

- Supply it with a Quatron Laser. It has its own small buffer.
- Ore and fluids can be switched on and off separately. Up to 5 **priority** filters are collected first.
- 4 module slots: speed, productivity, efficiency and quality.
- The bandwidth of the cable is often the limit, so give it a good one.

## Resource Catcher

<img src="images/ResourceCatcher.png" height="58" alt="Resource Catcher"> <img src="images/MFResourceCatcher5.png" height="110" alt="Large Resource Catcher"> <img src="images/MFResourceCatcher9.png" height="170" alt="Huge Resource Catcher">

A catcher picks up resources with everything that is in them. A filled catcher is called **capsule** here.

| Catcher | Area | Catches |
|---|---|---|
| Resource Catcher | 1 field | everything, also oil and endless ores |
| Large Resource Catcher | 5×5 | ore |
| Huge Resource Catcher | 9×9 | ore |

Place it on the resource, pick it up when it is done. Put the capsule down on **Dimensional Tiles**, and the resource lies there again.

### Large and huge catchers attract enemies

They take in one field after the other, 1.2 seconds each, always the ore that lies under the center. Meanwhile **enemies attack** in waves, every 15 seconds: up to 50 from a radius of 100 tiles, with the huge one up to 150 from 200 tiles.

- Set up turrets first, or park the Mobile Factory with its [Gun Deck](07-defense-and-exploration.md#gun-deck) next to it.
- If the catcher is destroyed, the ore inside is lost.
- If you take it down early, you keep what is already inside.
- Without danger (peaceful mode, no enemies) it takes twice as long instead.

All of this can be changed in the [settings](08-settings.md).

## Extractor

<img src="images/MFExtractor.png" height="170" alt="Extractor">

The Extractor mines capsules with real mining machines, without putting the ore on the ground:

1. Connect it to the Data Network.
2. Put in **capsules**, up to 10 of any size.
3. Put in **mining machines** that fit the resource: 3, with research 6 and 9. Each one needs its own modules.
4. The products go to the network. Fluids need a Deep Tank.

- **Ore**: all machines work on one capsule, then comes the next. An empty catcher goes back into the network.
- **Oil and endless ores**: one machine per capsule, all at the same time. The yield drops to a minimum and stays there, so you have a small source forever.
- If a resource needs a fluid such as sulfuric acid, the Extractor takes it from the network.

| Light | Meaning |
|---|---|
| green | works |
| orange | waits: storage full, acid missing, cable too slow, too little power |
| red | empty, or something is missing |
| off | no capsule, or stopped |

## Capsule Depot

A normal chest with 50 slots for capsules. Every Extractor on the same Data Network fetches new ones from it, on whatever level it stands. In the Extractor you choose whether it takes the same resource again, a fixed one, or none.

## A typical day

1. Drive to an ore field and place huge catchers, with the Gun Deck as protection.
2. Put the capsules into the Capsule Depot.
3. Drive on. The Extractors inside work on the way.
