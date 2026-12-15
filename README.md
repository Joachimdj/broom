<div align="center">

<img src="docs/images/icon.png" alt="Broom app icon" width="128">

# Broom

**See what fills your Mac, and clean it up safely.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) ![Swift 6](https://img.shields.io/badge/Swift-6-orange) [![License: MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img src="docs/images/overview-light.png" alt="The overview, with free space at the top and a card for each cleanup list" width="820">
</picture>

</div>

Broom is a native macOS app that scans your disk, explains what takes up space, and removes only what you choose.
It knows the places that grow unnoticed on a developer's Mac, such as simulators, package caches, AI models and
build folders, as well as the usual caches, logs and forgotten downloads.

Broom has no network code, no account and no tracking. Everything stays on your Mac.

## Contents

- [Features](#features)
- [Safety](#safety)
- [Installation](#installation)
- [Command line](#command-line)
- [Development](#development)
- [Known limits](#known-limits)
- [License](#license)

## Features

### Cleanup lists

| List | What it finds |
| --- | --- |
| **App Caches** | Temporary files of apps, including hidden graphics caches |
| **Logs** | Old activity and crash logs |
| **Developer Tools** | Xcode, iOS simulators, Android emulators, Docker, Unity, and caches of npm, Yarn, Gradle, pip, uv, Homebrew and others |
| **Project Build Files** | `node_modules`, `.build`, `Pods`, `target`, Python environments, Unity `Library` folders |
| **AI Models** | Hugging Face, LM Studio, Ollama, oMLX and loose model files |
| **Downloads** | The biggest downloads, pointing out installers, archives that look unpacked and likely copies |
| **Large Files** | Files over 100 MB in the rest of your home folder |
| **App Leftovers** | Data from apps that no longer seem to be installed |
| **Device Backups** | Local iPhone and iPad backups |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/developer-dark.png">
  <img src="docs/images/developer-light.png" alt="The Developer Tools list, grouped by tool, with a checkbox and an explanation for each item" width="820">
</picture>

### More tools

- **Applications** removes an app together with the data it stored.
- **Space Explorer** lets you walk through your disk, biggest folders first.
- **Other Data** breaks down everything the cleanup lists leave out, so no part of the disk stays unexplained.
- **Trash and Undo** puts back what Broom removed, for as long as it is in the Trash.

## Safety

Deleting files is easy. Broom is built around not deleting the wrong ones.

- **You decide.** Nothing is removed before you confirm a list of exactly what will go.
- **The Trash comes first.** Items move to the Trash and can be put back. The exception is simulators and their system
  images, which Apple's own tool deletes for good. Broom says so before you confirm.
- **Apps in use are left alone.** Broom checks running programs during the scan and again when you clean, including
  those that run without a window.
- **Protected places stay protected.** Every path is checked again right before it is removed. Broom refuses system
  files, keychains, mail, messages, iCloud Drive, photo libraries, and anything reached through a symbolic link.

Each suggestion has one of three levels:

| Level | Meaning | Selected for you |
| --- | --- | --- |
| Safe | Comes back by itself, such as caches and build results | Yes, unless the app is running |
| Review | Only you know if you need it, such as downloads and models | No |
| Manual | Another tool has to remove it, such as Docker or Ollama | No, Broom shows how |

> [!IMPORTANT]
> Space is free only after you empty the Trash. Check what is selected before you clean, and keep a backup.

## Installation

There is no ready-made download yet, so you build Broom yourself.

**You need** macOS 14 or later, and Xcode with Swift 6 or later.

```bash
git clone https://github.com/Joachimdj/broom.git
cd broom
scripts/build-app.sh
open dist
```

Drag **Broom** to your Applications folder, then turn it on under
**System Settings > Privacy & Security > Full Disk Access**. Without this, Broom skips app containers, device backups
and the Trash.

The script signs the app with your own certificate if you have one. Without a certificate the app still works, but
you have to allow Full Disk Access again after each build.

## Command line

Broom can print its suggestions without opening a window. This never removes anything.

```bash
/Applications/Broom.app/Contents/MacOS/Broom --report
```

| Option | Effect |
| --- | --- |
| `--all` | Lists up to 500 items per list instead of 12 |
| `--folder <path>` | Also lists the biggest folders inside `<path>` |

In a terminal, Broom has the terminal's permissions and not its own.

## Development

| Folder | Contents |
| --- | --- |
| `Sources/CDirScan` | Reads folders in bulk with `getattrlistbulk`, in C |
| `Sources/BroomCore` | The scanner, cleanup rules, safety checks and cleaner, without any interface |
| `Sources/Broom` | The SwiftUI app |
| `Tests` | Tests that work in temporary folders, away from your own files |

Run the tests with:

```bash
swift test
```

`BROOM_REAL_TRASH=1 swift test` also moves a file of its own to the real Trash and back.

### Adding a tool

The rules are in [`Analyzer.swift`](Sources/BroomCore/Analyzer.swift). A cache that a tool creates again by itself
takes one line in `addPackageManagers`, with its path in the home folder and the name to show:

```swift
(".cargo/registry", "Cargo registry"),
```

If the user has to do something to get the files back, use the `byHand` list below it, and explain what to do.
Please add a test with each new rule.

### Updating the pictures

The pictures in this file show invented data:

```bash
scripts/build-app.sh debug
open -n -W dist/Broom.app --args --snapshots "$PWD/docs/images" --demo --light -AppleLocale en_US
```

This writes `overview.png` and `developer.png`. Rename them to `overview-light.png` and `developer-light.png`, then do
the same with `--dark`.

## Known limits

- **Shared copies:** APFS can store identical copies of a file once. Broom counts each copy in full, so removing one
  can free less space than shown.
- **App Leftovers:** Broom recognises leftovers by their name. It skips anything it is unsure about, so it can miss some.
- **Tested versions:** Broom is developed and tested with Xcode 27.2 on macOS 26. Older versions should work from
  macOS 14, but are not tested.

## License

Broom is available under the [MIT License](LICENSE).
