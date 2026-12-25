---
name: pane
description: Change the settings of Pane, the macOS window manager and app switcher - keyboard shortcuts that open apps or arrange windows, gaps, insets and resize steps - or arrange the focused window. Use when the user mentions Pane, or asks to bind, change or remove a global shortcut for an app or window action.
---

# Pane

Change Pane with the `pane` command. Changes apply immediately, with no restart. If `pane` is not on the PATH, use `/Applications/Pane.app/Contents/Helpers/pane`.

```sh
pane list                      # current shortcuts and settings
pane bind ctrl+1 Safari        # open an app; moves the shortcut if the app had another
pane bind ctrl+cmd+h leftHalf  # arrange the focused window
pane unbind ctrl+1
pane set gap 12
pane apps chrome               # find an installed app's exact name
pane check --json              # {"ok", "problems", "running", "file"}
pane do leftHalf               # arrange the focused window now
pane help                      # every action, setting and key name
```

1. Run `pane list` before changing anything.
2. Make the change. `bind` refuses a shortcut that is already assigned. Ask before unbinding something the user didn't mention.
3. Run `pane check --json` and fix what it reports. Tell the user about anything only they can fix, such as Accessibility access or a shortcut macOS uses.

For many changes at once, edit `~/.config/pane/settings.json` and then run `pane check --json`. It is plain JSON without comments:

```json
{
  "version": 2,
  "apps": { "ctrl+1": "Safari", "ctrl+2": "com.apple.Notes" },
  "windows": { "ctrl+cmd+h": "leftHalf" },
  "layout": { "gap": 12, "maximizeInset": 32, "resizeStep": 40, "cycleSizes": true }
}
```

Each app and each action has at most one shortcut, and every shortcut needs ctrl, opt or cmd. If the file has a mistake, Pane keeps its last working settings until it is fixed.
