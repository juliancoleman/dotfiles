// ZSA Voyager, Colemak-DHm. Started from the Oryx layout YlKva/QzXnDn (kept in ../original) and kept
// here by hand since, because Oryx cannot do the repeat key. See ../README.md for the layout in words.
#include QMK_KEYBOARD_H
#include "version.h"

enum tap_dance_codes {
  DANCE_0, // one tap: /   two taps: backslash   three or more: that many slashes
};

// Home row, pinky to index: Alt, Super, Ctrl, Shift. Mirrored on the right hand.
#define HR_A LALT_T(KC_A)
#define HR_R LGUI_T(KC_R)
#define HR_S LCTL_T(KC_S)
#define HR_T LSFT_T(KC_T)
#define HR_N RSFT_T(KC_N)
#define HR_E RCTL_T(KC_E)
#define HR_I RGUI_T(KC_I)
#define HR_O RALT_T(KC_O)

// Left thumb: tapped it repeats the last key, held it is Shift. The F24 is never sent; it only gives
// the mod-tap something to carry, and process_record_user turns the tap into the repeat.
// As Shift it behaves like the plain Shift key it replaces: any key pressed while it is down is
// shifted at once, whichever is released first, and with either hand (see the two functions below).
// So a repeat is a tap of its own: let go of it before the next key.
#define REP_SFT LSFT_T(KC_F24)

// The system layer's keys with no standard key of their own. The session binds them
// (nixos/niri/config.kdl): F19 toggles Do Not Disturb, F20 is XF86AudioMicMute to the desktop, and the
// Print key alone or with a modifier takes the screenshots.
#define SYS_DND KC_F19
#define SYS_MIC KC_F20
#define SHOT_SCREEN KC_PSCR
#define SHOT_AREA S(KC_PSCR)
#define SHOT_WINDOW C(KC_PSCR)
#define SHOT_RECORD G(KC_PSCR)

const uint16_t PROGMEM keymaps[][MATRIX_ROWS][MATRIX_COLS] = {
  [0] = LAYOUT_voyager(
    LT(1, KC_ESC), KC_1, KC_2, KC_3, KC_4, KC_5,                KC_6, KC_7, KC_8,    KC_9,   KC_0,        KC_MINS,
    KC_GRV,        KC_Q, KC_W, KC_F, KC_P, KC_B,                KC_J, KC_L, KC_U,    KC_Y,   KC_SCLN,     KC_EQL,
    KC_TAB,        HR_A, HR_R, HR_S, HR_T, KC_G,                KC_M, HR_N, HR_E,    HR_I,   HR_O,        KC_LBRC,
    KC_QUOT,       KC_Z, KC_X, KC_C, KC_D, KC_V,                KC_K, KC_H, KC_COMM, KC_DOT, TD(DANCE_0), KC_RBRC,
                                     REP_SFT, KC_ENT,           KC_BSPC, KC_SPC
  ),
  // Held with Esc. The right hand does the work, since the left is holding the layer; the left hand's
  // own keys are the ones a free finger reaches from there. Screenshots sit where macOS has them: 3 the
  // screen, 4 an area, 5 a window, and under them the recording.
  [1] = LAYOUT_voyager(
    _______, KC_BRID, KC_BRIU, SHOT_SCREEN, SHOT_AREA,   SHOT_WINDOW,  SYS_MIC, SYS_DND, KC_MUTE, KC_VOLD, KC_VOLU, _______,
    _______, _______, _______, _______,     SHOT_RECORD, _______,      _______, KC_MS_L, KC_MS_D, KC_MS_U, KC_MS_R, _______,
    _______, _______, _______, _______,     _______,     _______,      _______, KC_LEFT, KC_DOWN, KC_UP,   KC_RGHT, _______,
    QK_BOOT, _______, _______, _______,     _______,     _______,      _______, KC_MPRV, KC_MPLY, KC_MNXT, _______, _______,
                                            _______,     _______,      KC_BTN1, KC_BTN2
  ),
};

// The lights are the typing heatmap, set at every start. The keyboard remembers its light effect across
// power cycles, and with a "next effect" key on the old layout one stray press had left it on plain red.
// There is no such key any more, and whatever is remembered no longer matters.
void keyboard_post_init_user(void) {
  rgb_matrix_enable_noeeprom();
  rgb_matrix_mode_noeeprom(RGB_MATRIX_TYPING_HEATMAP);
}

bool process_record_user(uint16_t keycode, keyrecord_t *record) {
  switch (keycode) {
    case REP_SFT:
      if (record->tap.count) { // tapped: repeat the last key, on the press and on the release
        repeat_key_invoke(&record->event);
        return false;
      }
      break; // held: Shift, which the mod-tap does by itself
  }
  return true;
}

// The repeat key repeats what came before it, never itself.
bool remember_last_key_user(uint16_t keycode, keyrecord_t *record, uint8_t *remembered_mods) {
  return keycode != REP_SFT;
}

// The thumb turns into Shift the moment another key goes down, instead of waiting out the tapping term.
bool get_hold_on_other_key_press(uint16_t keycode, keyrecord_t *record) {
  return keycode == REP_SFT;
}

// Chordal hold treats a hold with a key of the same hand as a tap, which is right for the home row and
// wrong for the thumb's Shift and for the layer key: both are meant to work with either hand.
bool get_chordal_hold(uint16_t tap_hold_keycode, keyrecord_t *tap_hold_record,
                      uint16_t other_keycode, keyrecord_t *other_record) {
  if (tap_hold_keycode == REP_SFT || tap_hold_keycode == LT(1, KC_ESC)) {
    return true;
  }
  return get_chordal_hold_default(tap_hold_record, other_record);
}

// ── The slash key's tap dance, as Oryx generated it ──
typedef struct {
    bool is_press_action;
    uint8_t step;
} tap;

enum {
    SINGLE_TAP = 1,
    SINGLE_HOLD,
    DOUBLE_TAP,
    DOUBLE_HOLD,
    DOUBLE_SINGLE_TAP,
    MORE_TAPS
};

static tap dance_state[1];

uint8_t dance_step(tap_dance_state_t *state);

uint8_t dance_step(tap_dance_state_t *state) {
    if (state->count == 1) {
        if (state->interrupted || !state->pressed) return SINGLE_TAP;
        else return SINGLE_HOLD;
    } else if (state->count == 2) {
        if (state->interrupted) return DOUBLE_SINGLE_TAP;
        else if (state->pressed) return DOUBLE_HOLD;
        else return DOUBLE_TAP;
    }
    return MORE_TAPS;
}

void on_dance_0(tap_dance_state_t *state, void *user_data);
void dance_0_finished(tap_dance_state_t *state, void *user_data);
void dance_0_reset(tap_dance_state_t *state, void *user_data);

void on_dance_0(tap_dance_state_t *state, void *user_data) {
    if(state->count == 3) {
        tap_code16(KC_SLASH);
        tap_code16(KC_SLASH);
        tap_code16(KC_SLASH);
    }
    if(state->count > 3) {
        tap_code16(KC_SLASH);
    }
}

void dance_0_finished(tap_dance_state_t *state, void *user_data) {
    dance_state[0].step = dance_step(state);
    switch (dance_state[0].step) {
        case SINGLE_TAP: register_code16(KC_SLASH); break;
        case DOUBLE_TAP: register_code16(KC_BSLS); break;
        case DOUBLE_SINGLE_TAP: tap_code16(KC_SLASH); register_code16(KC_SLASH);
    }
}

void dance_0_reset(tap_dance_state_t *state, void *user_data) {
    wait_ms(10);
    switch (dance_state[0].step) {
        case SINGLE_TAP: unregister_code16(KC_SLASH); break;
        case DOUBLE_TAP: unregister_code16(KC_BSLS); break;
        case DOUBLE_SINGLE_TAP: unregister_code16(KC_SLASH); break;
    }
    dance_state[0].step = 0;
}

tap_dance_action_t tap_dance_actions[] = {
        [DANCE_0] = ACTION_TAP_DANCE_FN_ADVANCED(on_dance_0, dance_0_finished, dance_0_reset),
};
