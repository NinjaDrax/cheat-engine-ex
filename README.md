<div align="center">

# Cheat Engine EX

**Find and change game resources by name. No memory addresses needed.**

An unofficial add-on for [Cheat Engine](https://github.com/cheat-engine/cheat-engine), with an optional Claude connection.

[![Download for Windows](https://img.shields.io/badge/Download_for_Windows-2ea44f?style=for-the-badge)](https://github.com/NinjaDrax/cheat-engine-ex/releases/latest/download/CheatEngineEX-Setup.exe)

![Version](https://img.shields.io/github/v/release/NinjaDrax/cheat-engine-ex?label=version&color=blue)
![Platform](https://img.shields.io/badge/platform-Windows-0078D6)
![Cheat Engine](https://img.shields.io/badge/Cheat_Engine-7.x-orange)
![Claude](https://img.shields.io/badge/Claude-optional-D97757)

[Install](#install) · [How to use](#how-to-use) · [Features](#features) · [Connect to Claude](#connect-to-claude) · [Original project](#original-cheat-engine-information)

</div>

---

> [!WARNING]
> For **offline single-player games only**. Close Cheat Engine before you play online, because anti-cheat systems can ban you for having it open. Back up your save file before changing anything.

## Install

1. Install [Cheat Engine](https://www.cheatengine.org) 7.x. You only do this once per PC.
2. Download and run **[CheatEngineEX-Setup.exe](https://github.com/NinjaDrax/cheat-engine-ex/releases/latest/download/CheatEngineEX-Setup.exe)**.
3. Restart Cheat Engine and click **Resources** in the top menu.

> [!TIP]
> To update, download and run the setup again.

## How to use

```mermaid
flowchart LR
    A["Type: wood 150"] --> B["Press Scan"]
    B --> C{"Does it say OK?"}
    C -- "No" --> D["Change the amount in game"]
    D --> E["Type the new amount"]
    E --> B
    C -- "Yes" --> F["Type the amount you want"]
    F --> G["Press Change to these amounts"]
```

Put each resource on its own line:

```text
wood 150
stone 80
iron 45
```

## Features

| Feature | What it does |
|:--|:--|
| **Resource panel** | Find and change resources by name, without Claude |
| **Several at once** | Scan many resources together, up to 8 per Claude request |
| **Automatic number types** | Checks whole and decimal numbers for you |
| **Saved progress** | Keeps your scans until the game is restarted |
| **Claude connection** | Ask for changes in plain language |
| **Approval popup** | Claude can't change anything until you click Yes |

### Coming next

- [ ] Game profiles that still work after a restart
- [ ] Resource names read directly from Unity games
- [ ] One-click Claude extension

## Connect to Claude

This part is optional. You need Python 3.10 or newer and Claude Desktop.

1. Leave the **Claude connection** box ticked at the end of setup.
2. In Claude Desktop, open **Settings > Developer > Edit Config** and add:

```json
{
  "mcpServers": {
    "cheat-engine-ex": {
      "command": "py",
      "args": ["C:\\Program Files\\Cheat Engine EX\\server.py"]
    }
  }
}
```

3. Fully quit and reopen Claude Desktop.

Then try asking: *"Find wood 150 and stone 80 in my game."*

| Tool | What it does |
|:--|:--|
| `find` | Finds or narrows down resources |
| `list` | Shows saved resources and their amounts |
| `set` | Changes amounts after you approve |

---

## Original Cheat Engine information

Cheat Engine is made by **Dark Byte** and its contributors. This add-on is not an official part of it. The links, donations and build steps below are for the original project.

| | |
|:--|:--|
| **Website** | [cheatengine.org](https://www.cheatengine.org) |
| **Help** | [Wiki](https://wiki.cheatengine.org/index.php?title=Main_Page) |
| **Forums** | [Official](https://forum.cheatengine.org) · [OpenCheatTables](https://opencheattables.com/) · [Fearless Revolution](https://fearlessrevolution.com/index.php) |
| **Social** | [Reddit](https://reddit.com/r/cheatengine) · [Twitter](https://twitter.com/_cheatengine) |
| **Donate to Cheat Engine** | [Patreon](https://www.patreon.com/cheatengine) · [PayPal](https://www.paypal.com/xclick/business=dark_byte%40hotmail.com&no_note=1&tax=0&lc=US) |

<details>
<summary><b>Build Cheat Engine from source (advanced)</b></summary>

<br>

You don't need this to use Cheat Engine EX.

1. Download [Lazarus 2.2.2](https://sourceforge.net/projects/lazarus/files/Lazarus%20Windows%2064%20bits/Lazarus%202.2.2/). Install `lazarus-2.2.2-fpc-3.2.2-win64.exe` first, then `lazarus-2.2.2-fpc-3.2.2-cross-i386-win32-win64.exe`.
2. Run Lazarus and click **Project > Open Project**. Select `cheatengine.lpi` from the `Cheat Engine` folder.
3. Click **Run > Build** or press <kbd>Shift</kbd> + <kbd>F9</kbd>.
   - You can also click **Run > Compile many Modes**. Tip: select the first three compile modes.
   - To run or debug from the IDE on Windows, run Lazarus as administrator.

Also compile any secondary projects you want to use:

| Project | Compile | Adds |
|:--|:--|:--|
| `speedhack.lpr` | 32- and 64-bit DLLs | Speedhack |
| `luaclient.lpr` | 32- and 64-bit DLLs | `{$luacode}` support |
| `DirectXMess.sln` | 32- and 64-bit | D3D overlay and snapshots |
| `DotNetcompiler.sln` | Default | The `cscompile` Lua command |
| `monodatacollector.sln` | 32- and 64-bit DLLs | Mono features to inspect a process's .NET environment |
| `dotnetdatacollector.sln` | 32- and 64-bit EXEs | .NET symbols |
| `dotnetinvasivedatacollector.sln` | Managed DLL | Runtime JIT support |
| `cejvmti.sln` | 32- and 64-bit DLLs | Java inspection |
| `tcclib.sln` | 32-32, 64-32 and 64-64 | `{$C}` and `{$CCODE}` in scripts |
| `vehdebug.lpr` | 32- and 64-bit DLLs | VEH debugger interface |
| `dbkkernel.sln` | No-sig version | Kernel-mode functions (Settings > Extra) |

For `dbkkernel.sln`, either boot with unsigned driver support or sign the driver yourself.

`.sln` files need Visual Studio, usually 2017.

</details>
