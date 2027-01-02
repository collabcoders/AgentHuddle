# Floating window (break the panel off the tray)

Johnny, 2026-12-27, verbatim: "I would like a feature where I can break it off the tray into a window (same size as the trey window), that I can move around my desktop that sits over all other apps, when I minimize it just shows the agent icon jumping up and down (of the actively working agent) or be still of the last completed agent.  When closed it just goes away but is still avaiable in the tray."

Decisions W1-W10 are the PM's reading of that. They are binding for the lane; Johnny may override any of them.

## Modes
One panel, one place at a time: `closed` (tray only) / `window` / `icon` (minimized). While it is a window or an icon, the tray popover never opens as a second copy.

- **W1 Break off.** Every header (`HeaderControls`) in the tray popover gets one more button, just before the X: symbol `macwindow.on.rectangle`, help `Open as window`. It closes the popover and shows the window in the same place on screen the popover had. The current screen (list, team, agent, settings) carries over, because it is the same `HuddleStore`.
- **W2 Window.** Same content and size as the tray panel: `HuddleRoot`, 340 pt wide, height follows the content exactly like the popover. The TOP edge stays put when the height changes. No title bar, no traffic lights, rounded corners (12), popover-like dark material, normal window shadow. It sits above all other apps, on every Space and over full-screen apps, and it stays visible when another app is active.
- **W3 Moving.** Drag it by its header (any part that is not a button). Rows, buttons, text fields and scrolling keep working and never move the window.
- **W4 Header buttons in the window.** The break-off button is replaced by minimize (symbol `minus`, help `Minimize`); the X closes the window (help `Close`).
- **W5 Icon.** Minimized shows ONLY the robot, no window background, frame or window shadow, about 44 pt, still above all apps. It can be dragged anywhere. A click without a drag opens the window again. Tool tip = the agent's title.
- **W6 Which robot.** In this order, over the agents that are not crossed off:
  1. an agent with an open request (oldest request first): still, with a small lime `?` badge. A question expires after 10 minutes, so the minimized app must not hide it.
  2. a `.working` agent: the one whose `workingSince` is latest (nil counts as oldest; ties: feed order). It JUMPS up and down, clearly visible from across the desk: 12 pt high, about 0.35 s up (ease out) and 0.35 s down (ease in), continuous, shadow staying on the ground.
  3. the last completed agent: `.done` or `.failed` with the latest `updatedAt`. Still, full colour (not dimmed).
  4. otherwise the most recently updated agent; still. With no agents at all: the neutral dim robot the empty list uses.
  The colour is the same `store.robotColor(for:)` the list uses (a PM's row and icon match).
- **W7 Close.** The window or icon goes away; the app keeps running in the tray and the tray icon opens the normal popover again.
- **W8 Tray icon, ⌃⌥A, reopening the app, clicking a notification** while in `window`/`icon`: bring the window to the front, open and focused (from `icon` it expands). ⌃⌥A on a window that already has the keyboard focus minimizes it. Esc in the window minimizes it too (a text field with text in it keeps Esc, as today). Tray behaviour in `closed` mode is unchanged.
- **W9 New request** while in `window`: same rule as the open popover today (go to the list unless a request is already on screen), without taking keyboard focus. In `icon`: stay an icon, show the badge, play the sound as today; the click then opens the list with the request. The popover does not open by itself in either mode.
- **W10 Remembering.** Mode and positions are saved (`AppSettings`). On a normal launch the app opens the way it was left: window, icon, or the tray popover as today. `HUDDLE_BACKGROUND` still launches with nothing on screen. A saved position on a display that is gone, or a changed screen layout while running, moves the panel fully onto a visible screen.

## Placement rules
- First break-off: window frame = popover content frame on screen, clamped to that screen's `visibleFrame`.
- Minimize: the icon's top-right corner takes the window's top-right corner, unless the window has not been moved since it was opened from the icon; then the icon goes back exactly where it was (so near a screen edge it does not creep on every open/minimize).
- Expand: the window's top-right corner takes the icon's top-right corner, clamped to the `visibleFrame` of the screen the icon is on.
- Height change: keep the top-left corner; if the bottom would leave the screen, move up just enough.
- Everything here is a pure function with tests.

## Resizing (window-resize lane)
Johnny, 2026-12-27 spec, D5: "I should be able to hold and drag the corners to resize like any
other app and when small the window scrollable." Window mode only; the popover is untouched.

- **Native resize.** `[.borderless, .nonactivatingPanel, .resizable]` on the window panel's style
  mask — every edge and corner resizes it the normal macOS way, no hand-made resize handles. The
  minimized icon keeps `[.borderless, .nonactivatingPanel]` (no `.resizable`): it stays fixed.
- **Size range.** Minimum 300x180 (`PanelPlacement.minimumWindowSize`, enforced live via
  `NSPanel.minSize` and on every saved-size read) — every header (list, team, detail with 4
  robots, settings) already fits there without truncation (`DetailHeader`'s `ViewThatFits` already
  falls back to a horizontal scroll for the robots row before 340 would be needed), so the width
  floor needed no widening. Maximum: the screen's own `visibleFrame` (`NSPanel.maxSize`, kept in
  sync with the screen the window is actually on, including across a screen change).
- **His size wins.** `FloatingPanelController` is the window panel's `NSWindowDelegate`:
  `windowWillStartLiveResize` flips `store.windowUserSized` to `true` the moment a real drag
  starts (never on a plain programmatic `setFrame` — break-off, minimize/expand and a screen-change
  reclamp all stay fit-to-content until an actual drag happens), and `windowDidEndLiveResize` saves
  the landed-on size (`AppSettings.windowSize`) and position. From that moment `contentHeightChanged`
  is ignored outright — a content change must never move a user-sized window again.
- **Fill instead of fit.** `HuddleRoot` reads one store flag, `windowUserSized` (gated on
  `surface == .window`, so the popover is never affected): before a resize it keeps today's look
  (340pt wide, body capped at 520pt, fit-to-content height); after one, the whole window fills with
  content at full width and the body (`ScrollView`) fills the remaining height and scrolls when it
  doesn't fit, scrolled-to-bottom fade measured against the real viewport height, not 520.
- **Saved and reused everywhere.** The size (and, since resizing from the top/left moves the
  window's own top-left corner, the position) is used on minimize/expand, close/reopen and
  relaunch; a smaller screen clamps what is shown (`PanelPlacement.clamp` already shrinks an
  oversized frame to whatever screen it lands on) without ever overwriting the saved value.

## Not in this version
Tearing the window off by dragging the popover (the break-off button does it instead), several icons at once.
