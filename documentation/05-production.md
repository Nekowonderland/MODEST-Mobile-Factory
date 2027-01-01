# Production

[Overview](README.md) | previous: [Data Network](04-data-network.md) | next: [Resources](06-resources.md)

Normal machines work inside the Mobile Factory as anywhere else, with Matter Interactors or belts. The two buildings on this page hold the machines **in themselves** and need neither.

| | Data Assembler | Process Line |
|---|---|---|
| | <img src="images/DataAssembler.png" height="120" alt="Data Assembler"> | <img src="images/MFProcessLine.png" height="120" alt="Process Line"> |
| For | many different products, small amounts | one long chain, mass production |
| Places | 6 machines, up to 16 with research | 4 stages, up to 14 with research |
| Machines per place | 1 | 5, with research 10, 25 and 50 |
| Intermediate products | from machine to machine, or through the network | in an internal buffer |
| Channels | 1 for every 2 machines | 1 per stage |
| Accepts | assembling machines, furnaces, rocket silos, labs | assembling machines and furnaces |

## Data Assembler, step by step

1. Connect it to a network, by a connection cable or a bundle.
2. Open it and click an empty slot with a machine in your hand.
3. Choose the recipe.
4. The machine fetches its ingredients from the network and sends the products back.

Put a whole chain into one Data Assembler: products go to the other machines in the building first. Order matters, the upper slots are served first.

## Process Line

It works the same way, but each card is a **stage** with many identical machines:

- **Click** with a machine in hand: add one. **Shift + click**: as many as possible. With an empty hand you take them out.
- 10 machines make 10 times as much and need 10 times the power. Every machine needs its own modules: 10 machines need 10 modules for each module slot.
- Everything between the stages stays in the **buffer** (500 of each product, adjustable up to 5,000, ten times as much for fluids). Only raw materials and finished products need bandwidth.
- The **Production** tab compares for each item what the line needs and makes. Green is covered, yellow is not enough.
- **Fill from storage** fetches the intermediate products that already lie in your storage, for a quick start.

Example, gears from ore:

| Stage | Machines | Recipe | Destination of the product |
|---|---|---|---|
| 1 | Electric furnaces | Iron plate | Inside only |
| 2 | Assembling machines | Iron gear wheel | Inside first, then network |

## Where a product goes

Every product has its own destination:

| Destination | Effect |
|---|---|
| Inside first, then network | other machines of the building first, the rest to the network (standard) |
| Inside only | never leaves the building, if nobody needs it the machine waits |
| Network only | always to the network |
| Network up to max, then destroy | for by-products: keeps a stock, and the machine never stops |
| Destroy | the product is lost |

**Max** next to it is the stock in the network at which the machine stops. The gray status "Full" only means that this goal is reached.

## More controls

- **Play and stop** for every card and for the whole building.
- **Upgrade button**: swaps the machines for the next better ones from the network. Or click the slot with another machine in your hand.
- **Modules** go into the slots of the card, beacons do not reach inside.
- **Blueprints** remember machines, recipes, modules and settings. What is missing stays as a plan and is fetched from the network as soon as it is there.
- **Surface conditions**: a recipe that needs Vulcanus only runs on a level with these properties, see [Planet floors](02-levels.md#planet-floors).

### With quality

As soon as a better quality is unlocked you can choose the quality of the recipe, **Takes up to** for furnaces and recyclers, and **Good from**: from this quality on a product counts as good, and is never destroyed or stuck.

### With items that spoil

**Takes first** decides between the oldest and the freshest items, **Keep for breeding** keeps a reserve that only the breeding recipe may use.

## What it costs

Besides the power for the machines, the root of the network pays Quatron (at purity 1):

| | Quatron per second |
|---|---|
| Data Assembler | 0.5 per machine |
| Process Line, per stage | 1 machine 0.5, 5 machines 4, 10 machines 10, 50 machines 81 |
| Everything that crosses the wall of the building | 0.05 per item |

What goes from machine to machine inside is free. Helpful research:

| Research | Effect |
|---|---|
| Pocket Stabilization 1 to 4 | 15, 30, 45 and 60 % less Quatron |
| Pocket Throughput 1 to 3 | +25 % bandwidth each |
| Pocket Expansion 1 to 5 | 2 more slots or stages each |
| Process Line Scaling 1 to 3 | 10, 25 and 50 machines per stage |
