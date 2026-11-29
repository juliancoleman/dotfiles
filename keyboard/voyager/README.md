# ZSA Voyager

Colemak-DHm, two layers. It began as the Oryx layout `YlKva`, revision `QzXnDn`, and is kept here by hand
because Oryx has no repeat key. The firmware the keyboard had before is in `original/`, with its keymap.

## The layout

Base layer. On the home row a key held is a modifier, tapped is its letter:

```
Esc/Sys   1     2     3     4     5          6     7     8     9     0     -
`         Q     W     F     P     B          J     L     U     Y     ;     =
Tab       A     R     S     T     G          M     N     E     I     O     [
          Alt   Super Ctrl  Shift                  Shift Ctrl  Super Alt
'         Z     X     C     D     V          K     H     ,     .     /     ]
                      Repeat/Shift  Enter    Backspace  Space
```

- **Home row**, pinky to index: Alt, Super, Ctrl, Shift, mirrored on the right hand. A hold together with a
  key of the *same* hand counts as a tap (chordal hold), so rolling over the home row types letters.
- **Left thumb**: tapped, it repeats the last key (`ll`, `ee`, an arrow, a shortcut). Held, it is Shift,
  and behaves like a plain Shift key: whatever is pressed while it is down is shifted, with either hand.
  So a repeat has to be a tap of its own, let go before the next key.
- **Esc**: tapped is Esc, held is the system layer.
- **`/`**: one tap `/`, two taps `\`.

System layer, while Esc is held. Blank keys do what they do on the base layer:

```
          Bri-  Bri+  Print                  Mic   DND   Mute  Vol-  Vol+
                                                   Mouse left, down, up, right
                                                   Left  Down  Up    Right
Boot                                               Prev  Play  Next
                      -   Light mode         Click  Right click
```

- Volume, mute, microphone mute, brightness, play/pause, next and previous send the standard keys, which
  the session already answers to (`nixos/niri/config.kdl`).
- **DND** sends F19, which the session binds to the shell's Do Not Disturb.
- **Boot** puts the keyboard into its bootloader for flashing. It needs two hands on purpose.

## Changing it

1. Edit `keymap/keymap.c` (the two tables at the top are the layers).
2. `./build.sh` builds it against ZSA's QMK (fetched once into `~/.cache/zsa-qmk`).
3. `./flash.sh`, then put the keyboard into its bootloader: hold Esc and press the bottom-left key, or
   press the reset button at the top left of the left half. The script waits for it, writes, and asks
   the keyboard what it now runs.

`./flash.sh --original` puts the Oryx firmware back. `./flash.sh --which` asks the keyboard which
firmware it runs: `dotfiles/voyager` is this one, `YlKva/QzXnDn` the original.

A bad firmware cannot lock the keyboard out: the bootloader is separate, and the reset button always
reaches it.

## Tuning the home row

The home-row keys keep the timing Oryx gave them: a modifier needs the key held for the tapping term
(200 ms) before it takes. If modifiers feel slow, `#define PERMISSIVE_HOLD` in `keymap/config.h` makes
"hold, tap another key, release" count as a modifier at once; the price is an occasional capital when
rolling between hands.
