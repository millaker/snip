# Snip

A fast, lightweight macOS screenshot and annotation tool built with Objective-C++.

## Features

- **Menu Bar Daemon**: Runs quietly in your macOS menu bar
- **Global Hotkey**: Configurable shortcut (default `⇧⌘S` / `Command+Shift+S`) to trigger capture instantly.
- **Interactive Annotation**: Annotate screenshots with rectangles, arrows, freehand drawings, and text before saving.
- **Start at Login**: Built-in toggle in Preferences

## Requirements

- **Operating System**: macOS 13.0 (Ventura) or later
- **Compiler**: Clang / Xcode Command Line Tools (`xcode-select --install`)
- **Build Tools**:
  - [CMake](https://cmake.org/) (>= 3.20)

## Building from Source

Clone the repository and build using CMake and Ninja:

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

The resulting application bundle will be located at `build/snip.app`.

### Universal Binary (Apple Silicon + Intel)

To build a universal binary that runs natively on both Apple Silicon (`arm64`) and Intel (`x86_64`):

```bash
cmake -B build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64"

cmake --build build
```

## Installation

### Method 1: Install to `/Applications`

Copy the built app bundle into your `/Applications` directory:

```bash
cp -R build/snip.app /Applications/Snip.app
open /Applications/Snip.app
```

### Method 2: Build a DMG Package

To generate a shareable `.dmg` installer:

```bash
cmake --build build --target package
```

The disk image will be generated under `build/Snip-<version>-macOS.dmg`. Double-click to open and drag `Snip.app` to `/Applications`.

## Permissions

On the first capture, macOS will prompt for **Screen Recording** permission:

1. Open **System Settings → Privacy & Security → Screen Recording**.
2. Enable the toggle for **Snip**.
