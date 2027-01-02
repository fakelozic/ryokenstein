# The design system of RyOS

What every design (ryo-style), app and drawing of RyOS has in common. A new one starts here. The colours and sizes of Glow are in
[`glow/src/look.zig`](glow/src/look.zig).

## Corners

**One curve everywhere: Apple's.** It runs into the straight side without a step (G2) and begins to bend early.

| | |
|---|---|
| Shape | a superellipse with the exponent `3.3` (`look.exponent`), within a hundredth of the radius of Apple's own |
| In a drawing (HTML) | `corner-shape: superellipse(1.7225)` together with `border-radius` |
| Windows | 12 |
| Menus, messages, open folders | 11 |
| Cards and wallpapers in Settings | 9 |
| Buttons, fields, rows in them | 5 |
| Dock | 16 |

- Never a plain circle's corner (`border-radius` alone, exponent 2): there the bend starts all at once, and it is seen.
- The curve needs a longer way than a circle's: the radius is one and a half times that of the circle that cuts off as much.
- zui's default is 5. So the exponent is always given: a box that leaves it out gets zui's.
- When a corner looks too round, the radius gets smaller. The curve stays.
- Only what is truly round is a circle: dots, round buttons, the ends of a switch or a slider (`circle_exponent`).
- Something round that lies in the corner of something round follows it: the inner radius is the outer one less the space between them.

## Edges and light

- Crisp and precise. No haze, blur or darkening around what is open; a thin line and a small, close shadow set it apart.
- What lies on top is lighter than what is under it, by day and by night.

## Colours

- **One grey, everywhere.** Windows, menus, the bar and the dock are a cool grey, the same with every choice of colour and over
  every wallpaper. A coloured ground is what makes a desktop look put together from parts: there is none.
- **The accent is the only colour**: what is chosen, where one is, what is on. One of Blue, Green, Orange, Pink, Grey, or two
  together: Pond (blue with a little yellow, how RyOS begins), Blue & orange, Blue & pink. They are in `ryo-cage/parts/accent`, and
  everything takes them from there. Each has a flat wallpaper of its own ("Still").
- **Muted is the one that also makes the ground darker and the signs of apps greyer.** It is a colour choice like the others, and
  nothing else changes with it.
- What waits for somebody is always orange, and what is wrong always the same red or amber: a choice of colour never hides that.
- By night nothing is black: grounds are a dark grey.
- Every word can be read on what it stands on. The tests in `glow/src/look.zig` name every colour that can't.

## The desktop

- It is a place to put things, not only a picture: what is copied is pasted there with Ctrl+V, and stays (`ryo-board`). Pictures
  there have small round corners, a fine line and a small shadow; the picked one has a ring in the accent colour. Each is a file in
  the Desktop folder, so Files shows it too.
- A right click there opens a small menu of what one does with a desktop, and no more.

## The bar, the dock and the bottom panel

- The bar is 30 high, the bottom panel 36. Each of the three is **Clear, See-through or Solid**; Clear, with nothing behind it, is
  how the bar and the dock begin.
- On a bright wallpaper the signs on a clear bar turn dark by themselves.
- The dock's icons begin at 28 and go from 16 to 64. No tray behind them, only a very slight shadow under each. The name of
  the app under the mouse is over its icon, and so is the line of a download.
- Apps that are kept there come first, then a thin line, then those that are only open.
- Two pins, never mixed up. The pin on the bar or the bottom panel keeps a window in front of the others. An app that is on
  every workspace has the sign of the workspaces above its icon, with a pin in the place of the fourth: the same drawing as in
  the menu. "Pin" and "Unpin" in the menu only say whether an app is kept in the dock.
- What is seldom needed isn't there until it is: the memory shows when it runs low, a card about it comes once.

## Centred for the eye

- What stands in the middle of something is centred by what is seen of it, not by the box a letter comes in. A letter's
  box has room for parts it doesn't have, so an F in a circle ends up too far left or too high. In the code: `kit.letter`
  for one letter, `zui.text.ink` for words.
- Something whose words change, such as a clock with seconds, is centred once by its widest words, so that it never moves.
- What looks bigger than its neighbours is made a little smaller. Digits after small letters are 93 % as tall.

## Choosing

- What is selected has a thin line in the accent colour in front of it, never a tick.
- A row under the mouse and a selected one never touch, and the one under the mouse is the softer of the two.
- Nothing moves, grows or gets bolder because something is chosen.
- The accent colour means "look here" and nothing else. In Alt+Tab it is only a trace of it.
- What a setting looks like is shown by a small picture of it, over something colourful where it is about glass.

## Sizes

- Small and calm. What opens shows what one came for and nothing around it: no title over a short list, no button to its
  settings.
- **Whole numbers, and even ones where something stands in the middle of something else.** Words are 12, 13, 14, 15, 18, 20 or
  24 high. Nothing is made to fit with half points or by drawing it at 95 %: take the next whole size.
- A window that is read up close, such as the messages behind the bell: words of 12 on lines of 16, pictures of 16.
- A menu or a short list: rows 24 high with 2 between, words of 13, pictures of 16, and as wide as its longest words.
- A scroll bar is 5 wide with round ends, 4 away from the edges, and only there while there is more to see (`kit.Bar`).
- The small windows of the panel (clipboard, internet) are equally wide: 345.
- An app opens as large as it needs to be useful, not as large as all it has: System Monitor is 900 × 700.

## Fields

- A field that has the keys shows a caret, also for a password. Over its words the mouse is a caret too.
- A press anywhere else ends it and keeps what was typed, like Enter. Escape gives it up.
- One of several is chosen from a list that shows all of them, never by pressing until the right one comes.

## Title bars

**The title bar works for the app.** Minimize, maximize and close share it with what the app needs most. A bar with only an
icon, a title and those three buttons is wasted space.

- What belongs in it, where the app has it: back and forward, where one is (breadcrumbs), search, tabs, making something new.
- Files is the example: the sidebar reaches up into it, and it holds back, forward and up, the breadcrumbs, a new file and
  search. Settings has little to put there, so it has back and forward, and that is enough.
- Only what is used often. An app with nothing useful for it keeps it plain: a button isn't invented to fill the space.
- It is 36 high in every app and never changes with the window. The window buttons are at its right end, always in the same
  place and of the same size: `zui.ui.WindowButtons`. The desktop's own title bars and Settings have the very same.
- An app without anything for a bar has only those three buttons, on its own page.
- In a window that isn't in use they stay, only paler (`window_buttons.quiet`).
- Some of it always stays empty, however narrow the window is: there the window is grabbed and moved.

## Icons

- **One icon is one drawing.** It is the same at 16 and at 256, in the dock, the menu, a title bar and Files. No simpler
  drawing for small sizes: then the icon changes when it grows, and looks like another one in the next place.
- So it has to work small. Look at it at 16, 22, 32, 48 and 128, on dark and on light.
- The small signs in a window (side list, title bar) are thin lines in one colour with a soft fill in their bodies, the same
  set in every app: `ryos/apps/shared/signs.zig`. They don't take the accent; only what is chosen does.
  The one exception is the side list of Files: folders and disks are real icons in colour there, 18, 22 or 28 pixels with the
  size of the window, as they are the things themselves.
- The signs beside the words of a menu are thin lines too, with one part in the accent colour.
- A sign that stands in a circle is as wide as it is high, or it never looks centred.
- Every app has a shape and a colour of its own. What makes them a family is how they are made: colour from light to deep, a
  light upper edge, a darker lip below, a soft shadow.

## What can't be undone

- It is asked about in a window of its own in the middle, never in a line at the edge: what goes, how much, and "This can't be
  undone". Everything else simply happens, and offers Undo for a few seconds.
- The button that starts it floats at the lower right of the list, in orange (`note`), over nothing one reads.

## Words

- Usual words, short sentences, and those of Linux: "log in", "root", "Open with sudo".
