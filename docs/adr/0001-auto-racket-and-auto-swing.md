# Players choose the shot, the game places the racket and swings

Players do not aim the racket or time the swing themselves: the racket is always placed automatically, a held shot
button arms a shot that is played automatically when the shuttle comes into reach, and the player's skill is in
choosing the shot early, its placement, footwork, and releasing close to contact for a perfect grade. We chose this
because the game is mobile first and arcade (anyone rallies in a minute), and because input reaches the server one
network trip late: with a 0.12 s swing window, a manually timed swing misses on ordinary connections.

## Considered Options

- Manual racket aiming (mouse or a second stick) and manual swing timing, as in the web version: precise but hard on
  touch, and the server already overrode the aimed racket with its own placement, so the aiming had no effect.
- A wider manual timing window with lag compensation: still loses rallies to lag and keeps the extra aiming input.

## Consequences

- Timing skill moves into the timing grade: perfect (release 0.04-0.20 s before contact after a 0.25 s hold),
  normal, mishit (armed under 0.10 s before contact, contact beyond 85% of reach, or no stamina). Mishits wear the
  string 3x and are the only hits that can snap it.
- The mouse is free and the camera needs no aiming view; do not bring back racket aiming without revisiting this.
