# Open items of tornpaper

Issues and requests. A new item gets the next number; a closed one is removed.

## Decisions

- The default resolution stays 300 dpi (220 makes smaller files).
- The default colour stays cream (white turns light grey from the grain).
- The default grain stays 1; bright colours may want `grain=0.5`.
- With `clip content` the tear only goes inwards.
- Licence LPPL 1.3c; author and maintainer Anton Alkin.

## Issues

- **T2** Small circles are irregular and, where the rim is very thin, can show
  short straight stretches of the fill's edge.
- **T3** White paper becomes light grey (the grain), and the pale rim is hard
  to see on a white ground.
- **T4** The shadow (100 dpi) shows fine steps at high zoom in poppler.
- **T7** A container that clips its content cuts off rim and shadow unless it
  has padding. Documented.
- **T17** A picture with a dark frame of its own can show a dark speck where
  the rim is very thin, if the frame is scaled to more than about 0.35 mm.
  `image options={trim=..., clip}` removes such a frame.

## Requests

- **T10** A sheet whose size follows its text or the page needs a shipped
  picture for every size. Sizes in steps, or a rim that stretches, would help.

## Not checked

- Linux and Windows; Preview itself, Acrobat, viewers in a browser, print.
