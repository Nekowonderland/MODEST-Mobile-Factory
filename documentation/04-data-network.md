# Data Network

[Overview](README.md) | previous: [Energy and Quatron](03-quatron.md) | next: [Production](05-production.md)

The Data Network replaces belts and robots: everything goes into one shared storage (the **pool**), and every connected device takes out what it needs. The way there is a **network cable**.

## How a network is built

```mermaid
graph LR
  subgraph Outside
    M1[Matter Interactor] --- AP[Access Point]
    RC[Resources Collector] --- AP
  end
  subgraph Control Room
    PORT[Port] --- POOL[(Pool)]
  end
  subgraph Factory Floor
    T[Terminal] --- H[Hub] --- DA[Data Assembler]
  end
  AP -. coupled .- PORT
  POOL --- T
```

1. A cable network needs a **root**: an Access Point, a hub or the terminal.
2. Devices connect to the root with cables, as straight or branched lines.
3. Every device occupies **channels** all the way to the root. Every root and every cable has only a limited number.

Without a free channel a device stands still. The window of the root shows used and free channels, and the priority of a device decides who gets one first.

## Cables

<img src="images/MFCable-copper-neutral.png" height="20" alt="Copper connection cable"> <img src="images/MFCable-dimensional-neutral.png" height="20" alt="Dimensional connection cable"> <img src="images/MFCable-crystal-neutral.png" height="48" alt="Dense crystallized network cable">

| Cable | Channels | Items/s per channel | Underground | Devices connect? |
|---|---|---|---|---|
| Copper connection cable | 1 | 10 | 6 tiles | yes |
| Copper network cable bundle | 4 | 10 | 6 tiles | only big ones |
| Dimensional connection cable | 1 | 40 | 8 tiles | yes |
| Dimensional network cable bundle | 4 | 40 | 8 tiles | only big ones |
| Crystallized connection cable | 1 | 120 | 10 tiles | yes |
| Dense crystallized network cable | 16 | 120 | 10 tiles | only big ones |
| Backbone cable | unlimited | unlimited | 12 tiles | no, only terminals and hubs |

- Think of a tree: a **bundle** as trunk, **connection cables** as branches to the devices.
- "Big ones" are the Data Assembler, the Process Line and the Extractor. They need several channels and may connect to bundles directly.
- There are neutral, red, green, blue and yellow cables. Different colors never connect, so two networks can run side by side. Neutral connects to every color.
- For fluids, 100 units count as 1 item.

## Hubs inside, Access Points outside

<img src="images/NetworkAccessPoint.png" height="130" alt="Network Access Point"> <img src="images/MFHub.png" height="90" alt="Hub"> <img src="images/MFMiniAccessPoint.png" height="50" alt="Mini Network Access Point">

| Root | Channels | Items/s to the pool | Where |
|---|---|---|---|
| Terminal | 4 | 160 | one per level, always there |
| Mini Hub | 8 | 60 | levels of the Mobile Factory |
| Hub | 32 | 400 | levels of the Mobile Factory |
| Mini Network Access Point | 8 | 60 | outside |
| Network Access Point | 32 | 400 | outside |

**On the levels:** run a **backbone cable** from the terminal to the hub. That is all: pool and Quatron come over the backbone.

**Outside:**

1. Put an Access Point on a constructible area of the Control Room. There it becomes a **port**.
2. Put an Access Point outside where you need it.
3. Open it and couple it to the port.

A small port has one place, a big one four. A small Access Point takes one place, a big one takes all four. Quatron comes along through the port.

More than one root in the same cable network is allowed: the others step in when one fails.

Without Quatron a root still works, but only with a tenth of its bandwidth. Higher purity makes it faster and cheaper, see [Quatron](03-quatron.md).

### Other planets

An Access Point outside is connected only while the Mobile Factory stands on the same surface. The **Interplanetary Uplink** on a planet keeps the connection when you leave: 10 items/s, by research up to 100, for 5 Quatron per item at purity 1.

## Storage

<img src="images/DeepStorage.png" height="100" alt="Deep Storage"> <img src="images/DeepTank.png" height="100" alt="Deep Tank"> <img src="images/DataStorage.png" height="100" alt="Data Storage">

| Storage | Holds | Extras |
|---|---|---|
| Internal inventory | 10,000 items of any kind | always there |
| **Data Storage** | +1,000 for the internal inventory | up to 5 Capacity Cards, +2,000 each for a little Quatron |
| **Deep Storage** | unlimited amount of one item | Quality Cards: one more quality each. Stasis Card: items spoil 10 times slower |
| **Deep Tank** | 10,000,000 of one fluid | |
| **Network Storage** | 5 kinds, 2,000 items | stands in a cable network and works without the pool |

Data Storage, Deep Storage and Deep Tank belong on the constructible areas of the Control Room.

New items go into a Deep Storage with a matching filter first, the rest into the internal inventory. For fluids you need a Deep Tank with the right filter, there is no general storage for them.

> Give everything you produce in large amounts a Deep Storage. If the internal inventory is full, all machines without one come to a halt.

## Getting things in and out

| Building | For |
|---|---|
| **Matter Interactor** | Sends the content of its inventory to the network, or keeps it filled with one item. Inserters can work on it. A circuit signal can set the item |
| **Fluid Interactor** | The same for fluids and pipes |
| **Network Explorer** | Browse the whole stock, take items, put items in. The terminal can do this too after its research |
| **Auto Sorter** | Throw anything in: a chest with 20 slots that puts every item into the right storage |
| **Supply Bridge** | Provider chest for logistic robots. Pick up to 10 items with an amount, the network keeps them filled |
| **Return Bridge** | Storage chest for logistic robots, everything in it is sorted into the network |
| **Matter Link** | Equipment for your armor: fills your logistic requests and empties your trash slots without robots. Needs charged Quatron cells in the same armor. Works on the levels and within 50 tiles of the Mobile Factory or a coupled Access Point, MK2 on the whole planet |

## When something does not work

| What you see | Usually the reason |
|---|---|
| "No connection" | No cable to a root, a bundle where a connection cable is needed, or two different colors |
| No channel | The cable or the root is full: use a bundle, a second root or a higher priority |
| Everything is very slow | The root has no Quatron, or the cable is too thin |
| "Not coupled" | The Access Point outside has no port in the Control Room |
| "Coupled, but the Mobile Factory is not on this surface" | You need an Interplanetary Uplink |
| "No Deep Tank" | Set up a Deep Tank with this fluid as filter |

Old saves can switch back to the wireless Access Points of the original mod, see [Settings](08-settings.md).
