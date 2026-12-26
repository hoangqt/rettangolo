# rettangolo

rettangolo is a macOS menu bar window manager. Its window layout rules are
implemented in Blood; a small Objective C host connects those rules to
AppKit, Carbon global hotkeys, and the macOS Accessibility API.

## Build

```sh
./build.sh
```

## Shortcuts

All shortcuts use Control + Option:

- Left: move to the left half of the active screen
- Right: move to the right half
- Up: move to the top half
- Down: move to the bottom half
- Return: maximize within the active screen's visible area
