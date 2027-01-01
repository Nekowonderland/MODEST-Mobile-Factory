# Installation from GitHub

[Overview](README.md) | next: [Getting started](01-getting-started.md)

GitHub always has the newest state of the mod, even before a release. It can contain unfinished things, so make a copy of your save before you update.

**You need** Factorio 2.1 or newer. Space Age is not required. The original *Mobile Factory* must not be active at the same time, both define the same buildings.

## The mods folder

| System | Folder |
|---|---|
| Windows | `%APPDATA%\Factorio\mods` |
| Linux | `~/.factorio/mods` |
| macOS | `~/Library/Application Support/factorio/mods` |

If you use the zip version of Factorio without an installer, the folder `mods` is inside the Factorio folder. It appears after the first start of the game.

## Way 1: download the zip

The easy way if you only want to play.

1. On the [GitHub page](https://github.com/Nekowonderland/MODEST-Mobile-Factory) click **Code → Download ZIP** (about 90 MB).
2. **Rename the file** to `MODEST_Factory_<version>.zip`, for example `MODEST_Factory_0.12.1.zip`. The version is in the file `info.json` inside the zip, and both must match.
3. Move it into the mods folder. Do not unpack it.
4. Start Factorio and switch on **MODEST - Mobile Factory** under **Mods**.

To update, delete the old zip and repeat these steps.

## Way 2: clone with git

Better if you want to update often or change something yourself. Close Factorio, open a terminal in the mods folder and run:

```sh
git clone https://github.com/Nekowonderland/MODEST-Mobile-Factory.git MODEST_Factory
```

The last word matters: the folder **must** be called `MODEST_Factory`, otherwise Factorio does not find the mod.

To update:

```sh
cd MODEST_Factory
git pull
```

Then restart Factorio. The full history makes the clone a bit bigger than the zip, `git clone --depth 1 ...` leaves it out.

### Keep the clone somewhere else

Clone it wherever you like and put a link into the mods folder.

Linux and macOS (adjust the mods folder on macOS):

```sh
ln -s /path/to/MODEST-Mobile-Factory ~/.factorio/mods/MODEST_Factory
```

Windows, in the command prompt (`cmd`):

```bat
mklink /J "%APPDATA%\Factorio\mods\MODEST_Factory" "C:\path\to\MODEST-Mobile-Factory"
```

## Changing something yourself

There is no build step, Factorio reads the files directly.

| You changed | To see it |
|---|---|
| `control.lua`, `scripts/` | load the save again |
| `data*.lua`, `settings.lua`, `prototypes/`, `locale/`, `migrations/`, `graphics/` | restart the game |
| `utils/` | restart the game to be safe, some files are used by both |

- Errors are in `factorio-current.log`, in the folder above `mods`.
- With [Lua](https://www.lua.org/) installed, `lua Tests/test_network.lua` checks the network and the storages without the game. Run it in the main folder of the mod. The folder `Tests` is only in the clone, not in the zip.
- How the code is organized: [CLAUDE.md](../CLAUDE.md).

Found a bug? Open an [issue](https://github.com/Nekowonderland/MODEST-Mobile-Factory/issues) with the version, what you did, and the log. Improvements are welcome as a pull request.

## When it does not work

| Problem | Reason |
|---|---|
| The mod is not in the list | wrong name: a zip needs the version in its name, and a folder must be called `MODEST_Factory` |
| Error about the version | the version in the file name differs from the one in `info.json` |
| Strange behavior after an update | the mod is there twice, as zip and as folder: keep only one |
| Conflict with *Mobile_Factory* | switch off the original mod |
| A save of the original mod starts without your Mobile Factory | the mod has a new internal name, so the data of old saves is not taken over. Keep a copy of the save and do not overwrite it |
| Multiplayer: mods do not match | all players and the server need exactly the same files |
