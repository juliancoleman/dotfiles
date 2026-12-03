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
                            Repeat  Enter    Backspace  Space
```

- **Home row**, pinky to index: Alt, Super, Ctrl, Shift, mirrored on the right hand. That is the usual
  order (Super, Alt, Ctrl, Shift) with the first two swapped, so that Super is under the ring finger while
  the pinky holds Esc for the arrows. A hold together with a key of the *same* hand counts as a tap
  (chordal hold), so rolling over the home row types letters.
- **Left thumb**: repeats the last key (`ll`, `ee`, an arrow, a shortcut with its modifiers). Held, it
  holds that key down. Shift is on the home row only (T and N).
- **Esc**: tapped is Esc, held is the system layer.
- **`/`**: one tap `/`, two taps `\`.

System layer, while Esc is held. Blank keys do what they do on the base layer:

```
held      Bri-  Bri+  Screen Area Window     Mic   DND   Mute  Vol-  Vol+
                            Record                 Mouse left, down, up, right
                                                   Left  Down  Up    Right
Boot                                               Prev  Play  Next
                                             Click  Right click
```

- **Screenshots** sit where macOS has them: 3 the whole screen, 4 an area, 5 the focused window, and
  under the 4 the screen recording, pressed once to start and again to stop. They send the Print key,
  alone and with Shift, Ctrl and Super, which the session binds (`nixos/niri/config.kdl`).
- Volume, mute, microphone mute, brightness, play/pause, next and previous send the standard keys, which
  the session already answers to.
- **DND** sends F19, which the session binds to the shell's Do Not Disturb.
- **Boot** puts the keyboard into its bootloader for flashing. It needs two hands on purpose.

The lights are the typing heatmap; there is no key to change the effect. The keyboard remembers its
effect (the Oryx layout had a key for it at Esc+Enter, which is how it came to be plain red), and reads
that memory again whenever the link between the halves drops and comes back. So the firmware writes the
heatmap into that memory at the first start that finds anything else there.

## Changing it

1. Edit `keymap/keymap.c` (the two tables at the top are the layers).
2. `./build.sh` builds it against ZSA's QMK (fetched once into `~/.cache/zsa-qmk`).
3. `./flash.sh`, then put the keyboard into its bootloader: hold Esc and press the bottom-left key, or
   press the reset button at the top left of the left half. The script waits for it, writes, and asks
   the keyboard what it now runs.

`./flash.sh --original` puts the Oryx firmware back. `./flash.sh --which` asks the keyboard which
firmware it runs: `dotfiles/voyager` is this one, `YlKva/QzXnDn` the original. In the bootloader by
accident? `./flash.sh --leave` takes it out again without writing anything; so does unplugging it.

A bad firmware cannot lock the keyboard out: the bootloader is separate, and the reset button always
reaches it.

## Tuning the home row

The home-row keys keep the timing Oryx gave them: a modifier needs the key held for the tapping term
(200 ms) before it takes. If modifiers feel slow, `#define PERMISSIVE_HOLD` in `keymap/config.h` makes
"hold, tap another key, release" count as a modifier at once; the price is an occasional capital when
rolling between hands.
