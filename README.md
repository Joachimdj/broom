# Broom

A Mac app that shows what takes up space and helps you remove it.

## Build

You need macOS 14 or later and an Xcode with Swift 6 or later. It was made and tested with Xcode 27.2 on macOS 26.

```bash
scripts/build-app.sh
```

This creates `dist/Broom.app`, signed with your own certificate if you have one. Without one it still runs, but macOS
asks for Full Disk Access again after every build. Drag it to Applications if you want to keep it. Turn on Broom under
System Settings > Privacy & Security > Full Disk Access, or it skips app containers, device backups and the Trash.

## How it decides

| Label in the code | Meaning | Ticked for you |
| --- | --- | --- |
| `safe` | Comes back by itself: caches, logs, build results | Yes, unless the app is running |
| `review` | You decide: downloads, models, simulators, project folders | No |
| `manual` | Another tool must do it: Docker, Ollama, Unity editors | Cannot be ticked |

- Everything goes to the Trash and can be put back, except simulators and simulator systems. Apple's `simctl`
  deletes those for good, and the app says so before you confirm.
- Space is free only after the Trash is emptied.
- Every path passes `SafetyGuard` right before it is removed. It refuses system folders, keychains, mail, iCloud Drive,
  photo libraries, anything behind a symlink, and anything outside your home folder other than whole apps.
- What is running is checked when you scan and again when you press Clean, background processes included.

**Other Data** shows everything the lists leave out: your files, app data, apps, macOS and the Trash. Its parts add up
to the number in the overview. Clicking a row opens that place in Space Explorer, or the app under Applications.

Sizes are what files use on disk. Files that APFS shares between copies count in full for each copy, so removing them
can free less than shown.

## Code

- `Sources/CDirScan`: reads folders in bulk with `getattrlistbulk`
- `Sources/BroomCore`: scanner, rules (`Analyzer.swift`), safety guard, cleaner. No interface.
- `Sources/Broom`: the SwiftUI app

To teach it about another tool, add a line in `Analyzer.swift` and a test.

```bash
swift test
dist/Broom.app/Contents/MacOS/Broom --report        # prints the suggestions, changes nothing
```

`BROOM_REAL_TRASH=1 swift test` also tests the real Trash with a file of its own.

## License

[MIT](LICENSE). Broom removes files, so check what is ticked before you clean, and keep a backup.
