# The Glow look

The colours our own apps share, so that they look like one family, and the light some of them have. It was part of zui until
1 January 2027. zui is building blocks for any app, so a look doesn't belong there.

An app takes it beside zui:

```zig
// build.zig
const zui = b.dependency("zui", .{ .target = target, .optimize = optimize });
const ryo = b.dependency("ryokenstein", .{});
exe.root_module.addImport("look", @import("ryokenstein").look(ryo, zui));
```

`colors(is_dark)` gives the dark or the light set: cool greys, one blue, and one orange (`hot`) for what is chosen. A chosen row
has `sel` behind it and a 2 px line of `hot` in front.

All its colours for letters read at 4.5:1 or better on all four surfaces (`bg`, `flat`, `elev`, `pop`), and there under the
pointer (`fade`) and when chosen (`sel`). Lay one of the two over a surface, not both: a chosen row stays as it is under the
pointer.

Colour alone doesn't say everything here:

- **Chosen** is hardly lighter than the rest (1.1 : 1). The line of `hot` tells it, so never leave that out.
- **Good and bad** are equally light. Without the colour, on a grey picture or for one man in twelve, they are the same: put a
  tick, a cross or a word with them.
- **A menu (`pop`) over a card (`flat`)** has the same colour as the card. It needs an edge or a shadow.

## RyOS's own colours

RyOS tells its apps which colours it is drawn with. `setting` says where; zui's `dbus.look` asks there, and
`Accent.of(numbers)` reads the answer. `with(is_dark, accent)` is the same set in those colours: `hot`, the letters on it, `cool`
and `sel` change, the greys never do. Any other desktop has none: then `orelse softBlue(is_dark)` is the soft blue RyOS begins
with, without the yellow beside it.

## The light

`Painter` paints it: blue with orange low in it, breaking into fine grain, or in the colours of `Picture.accent`.

- It lies along the picture's bottom, highest at the right, and is clear above, so it can go over any colour. It stands still at
  the right edge when the window gets wider.
- It is painted once, and again only when the picture asked for is another one. At 160 × 116 logical pixels that takes well under
  a millisecond.
- `Picture.size` makes the shape smaller; the grain stays as fine. A picture `Picture.tall * size` logical pixels high holds all of
  it. In a pane less high than that, clip it to the pane.
- Don't put words on it. What has to lie there gets a solid plate, as Tally's keys have.

`zig build test` in the top folder runs its tests.
