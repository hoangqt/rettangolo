# rettangolo

rettangolo is a small app to move and resize windows in macOS using keyboard shortcuts.

## Build

Running the build script with no arguments builds both macOS architectures:

```sh
./build.sh
```

It writes the Apple Silicon build to `dist/rettangolo-silicon.app` and the Intel (x86_64) build to `dist/rettangolo-intel.app`. To build only one architecture, use `./build.sh silicon` or `./build.sh intel`.

## Shortcuts

All shortcuts use Control + Option:

- Left: move to the left half of the active screen
- Right: move to the right half
- Up: move to the top half
- Down: move to the bottom half
- Return: maximize within the active screen's visible area
