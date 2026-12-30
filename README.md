<div align="center">
  <img src="docs/icon.png" width="128" alt="TypeFinder icon">
  <h1>TypeFinder</h1>
  <p>Find every file of a given type on your Mac: every <code>.mp4</code>, every <code>.pdf</code>, or any extension you name.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-26%2B-black" alt="macOS 26 or later">
    <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
  </p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img src="docs/screenshot-light.png" alt="TypeFinder listing 17 videos, with file types in the sidebar">
</picture>

## Why not Spotlight?

Spotlight only finds what it has indexed. On the Mac this was built on, it returned 186 `.mp4` and `.pdf` files in the home folder, while the disk held 6,263. TypeFinder reads the disk directly, so hidden folders, `node_modules` and package contents are included.

## Features

- **One scan, every type.** Video, PDF, images, audio, documents and archives are collected together, so switching between them is instant.
- **Your own types.** Group several extensions under a name and an icon. They stay in the sidebar between launches.
- **Any extension.** Type `.psd` in the toolbar for a one-off search. Packages such as `.app` work too.
- **Search where you want.** Your home folder, the whole Mac, or any folder or drive.
- **Familiar actions.** Sort, filter by name, Quick Look, open, copy the path, or show the file in Finder.
- **Private.** The app makes no network requests and never changes or deletes your files.
- **Apple frameworks only.** SwiftUI and AppKit, with no third-party dependencies.

The interface is available in English, Vietnamese and Simplified Chinese. It follows your macOS language. To choose another one, use the **Language** menu in the menu bar.

## Install

There is no prebuilt download yet, so build it from source. You need macOS 26 or later and Xcode 26 or later.

```sh
git clone https://github.com/bonnguyenitc/type-finder.git
cd type-finder
./build.sh
open dist/TypeFinder.app
```

To keep it, copy `dist/TypeFinder.app` to `/Applications`.

### Full Disk Access

macOS blocks apps from reading some folders. When that happens, the status bar shows **Results Are Incomplete**. To include those folders, turn on TypeFinder in **System Settings → Privacy & Security → Full Disk Access**, reopen the app and scan again.

The build is signed ad hoc, so macOS may ask for permission again after you rebuild.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| <kbd>⌘N</kbd> | Add a file type |
| <kbd>⌘R</kbd> | Scan again |
| <kbd>⌘.</kbd> | Stop scanning |
| <kbd>Space</kbd> or <kbd>⌘Y</kbd> | Quick Look |
| <kbd>⌘O</kbd> | Open |
| <kbd>⇧⌘R</kbd> | Show in Finder |
| <kbd>⌘C</kbd> | Copy the files |
| <kbd>⌥⌘C</kbd> | Copy the paths |

## How it works

`FileScanner` walks the folder tree with one thread per performance core. Each thread calls `getattrlistbulk(2)`, which returns names and types for many entries at once. Extensions are compared as raw bytes, and size and date are read only for files that match.

Scanning a home folder of about 3.5 million entries on a Mac with 8 performance cores:

| Method | Time |
| --- | --- |
| TypeFinder's scanner | about 12 s |
| `find` | 20 s |
| `FileManager.enumerator` | 63 s |

These are single-machine measurements, excluding `~/Library/Containers` and `~/Library/Group Containers`. Your times will vary with the disk and with what macOS has cached.

### Limits

- Results are kept in memory only, so each launch starts with a new scan.
- A scan stays on one volume. Choose external and network drives separately.
- Symbolic links are not followed.
- Extensions are limited to 16 ASCII characters. For `archive.tar.gz`, search for `gz`.

## Development

```sh
swift test
```

To check the scanner against `find` on a real folder:

```sh
TYPEFINDER_COMPARE="$HOME" swift test -c release -Xswiftc -enable-testing --filter matchesFind
```

| File | Role |
| --- | --- |
| `FileScanner.swift` | Parallel disk walk and extension matching |
| `FinderModel.swift` | File types, scan state, sorting and filtering |
| `FileTable.swift` | Results table, built on `NSTableView` to stay fast with 100,000+ rows |
| `ContentView.swift` | Window, toolbar and sidebar |
| `CategoryEditor.swift` | Sheet for adding and editing file types |
| `Localizable.xcstrings` | All interface text and its translations |

### Translations

All text lives in `Localizable.xcstrings`, which you can edit in Xcode. To add a language, translate every string, then add its code to `CFBundleLocalizations` in `Info.plist`, to `AppLanguage.swift` and to the list in `LocalizationTests.swift`. `swift test` fails if a translation is missing.

## Contributing

Issues and pull requests are welcome. For a larger change, please open an issue first. Run `swift test` before you submit, and keep the project free of third-party dependencies.

## License

[MIT](LICENSE) © 2026 Thoai Nguyen
