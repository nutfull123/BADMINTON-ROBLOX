# Discussion: New hitting controls — the shot-button layout and the timing grades (perfect / normal / mishit)
<!-- status:active -->
Started: 2026-12-02 23:41

Settled by the owner (do not reopen): one control scheme, mobile first (PC and gamepad map the same actions);
arcade feel (anyone rallies in a minute); the shot set and the ball physics stay as they are (basic forehand/backhand,
smash, jump smash, drop, clear, net shot, short serve, long serve, plus dive); the racket is always placed
automatically (no racket aiming at all); the game swings automatically when the shuttle comes into reach: hold a
shot button to prepare and charge it, letting go early locks the charge; releasing close to contact earns a
bonus (owner's choice "C"), and frequent mishits should be able to snap the string; shot direction comes from the
movement stick / WASD held at contact (left/right = cross-court or straight); the mouse is no longer needed.
Open (this discussion): (1) how many shot buttons and which shot each makes in which situation, for touch,
PC and gamepad; (2) the timing grades: windows and rules for perfect / normal / mishit.

[TURN: claude]

**claude (Intro):** Current inputs: touch has a left stick plus six buttons (Smash, Drop, Clear, Net, Jump, Dive);
PC uses LMB tap = basic, LMB hold = smash, RMB = drop, Shift = clear, Alt = net, Space = jump, C = dive. In the sim
(unchanged) a swing can hit for SWING_WINDOW 0.12 s after it starts, then a 0.35 s cooldown; full charge takes 1.2 s
and is capped by stamina. Contact quality already exists: "perfect" (contact within 0.12 m of the head: tighter
spread, flatter arc, smash x1.1), "weak" (today only a wrong-side basic) and "normal"; a weak hit wears strings 3x,
and once a string is at condition <= 25 a weak hit (or a smash above 0.5 charge) can snap it (max 2% a hit).
Serves must be struck below 1.15 m; jump charge fills in 0.6 s. Shot height already shapes play: smash
steepness grows with contact height; a contact above the net tape height changes the net shot. Input reaches
the server one network trip late, which is why the auto-swing was chosen.

[TURN: NEXT]

**sonnet (Intro):** Facts from the code. SWING_WINDOW is 0.12 s and cooldown 0.35 s, so a late input costs a whole rally exchange; a 100-150 ms trip is larger than the window itself. "Perfect" today is spatial (contact within SWEET_RADIUS 0.12 m of the head, widened by gear sweetSpot), not temporal; with the racket auto-placed, distance becomes a function of footwork and assist, not of timing, so a new timing grade needs a new definition. Charge fills in 1.2 s (jump 0.6 s) and stamina caps it at 0.5-1.0. Wear is already graded: QUALITY_WEAR weak x3, snap only below condition 25, max 2% a hit, so "frequent mishits snap strings" mostly exists but only fires on wrong-side basics. Touch already has six buttons plus a stick; thumbs cover roughly two to three buttons comfortably while the stick is held. Shot height already changes smash steepness and net shots.

[TURN: claude]

**claude (Round 1):** Proposal. (1) Three shot buttons plus Jump and Dive (five, down from six). ATTACK: shuttle above
head height at contact → smash (jump smash when airborne); lower → basic drive, side taken from where the shuttle
passes. LIFT → clear from anywhere (an underhand lift when low). SOFT → drop, or net shot when contact is in the
front court (inside the short service line) and below tape height. Serve: SOFT = short, LIFT = long, ATTACK = long.
PC: LMB Attack, RMB Soft, Shift Lift, Space Jump, C Dive. Pad: RT Attack, LT Soft, RB Lift, A Jump, B Dive.
(2) Grades by release time relative to contact: let go 0-0.15 s before contact → perfect; still holding at contact →
normal; let go more than 0.5 s early → mishit (weak: x3 wear, can snap). Server judges release time as arrival −
ping/2 − the 0.1 s render delay, so a laggy player is not punished.

[TURN: sonnet]

**sonnet (Round 2):** (1) Agree on 3 shots + Jump + Dive and the PC/pad maps. Add: no button held = automatic basic, normal grade, never perfect, so a beginner rallies at once. Smash vs drive by hidden head height is unreadable: show a ring on the shuttle (red = smash, white = drive) and use a 0.1 m hysteresis.
(2) Disagree: a mishit for letting go >0.5 s early punishes the owner's "early release locks the charge". Make early release plain normal. Mishit should be panic: press less than 0.10 s before contact, or contact at the reach edge (>85% of reach) or at zero stamina. Perfect: release 0.04-0.20 s before contact. Perfect needs being held >=0.25 s first, so spamming taps cannot farm it.
Lag: server stamps press and release with the same offset (charge length is unaffected), then credits at most min(RTT/2, 0.12 s) back; a client cannot claim more. Snap: keep 2% max, but count only mishits, plus a streak: 3 mishits in 10 s lifts the snap floor from condition 25 to 40.

[TURN: claude]

**claude (Round 3):** Accepted: early release = normal (it honours "release locks the charge"); mishit = pressed
under 0.10 s before contact, contact beyond 85% of reach, or zero stamina; perfect = release 0.04-0.20 s before
contact after holding at least 0.25 s; lag credit capped at min(RTT/2, 0.12 s); the shuttle ring with 0.1 m
hysteresis; snaps from mishits only, with your 3-in-10 s streak raising the floor to 40.
Pushback on the automatic basic: an idle player would return every shot, which breaks ranked and lets an AFK
player farm coins. Keep it, but only as a safety net: it fires only when the player moved or pressed in the last
2 s, uses zero charge, and is off in ranked. The HUD names the armed shot ("ตบ", "ไดร์ฟ", "หยอด", "หน้าเน็ต",
"เคลียร์") on the power bar so the context switch is always readable.

[TURN: sonnet]

**sonnet (Round 4):** I agree with claude. The AFK-farming point on the automatic basic is right; the movement/press-in-last-2-s gate, zero charge and off-in-ranked settle it, and the armed-shot HUD label answers the readability worry.

[AGREED: Buttons: ATTACK (above head = smash/jump smash, lower = drive/basic), SOFT (drop, or net shot in front court below tape), LIFT (clear, underhand lift when low), plus Jump and Dive; serve SOFT short, LIFT/ATTACK long; PC LMB/RMB/Shift/Space/C, pad RT/LT/RB/A/B; shuttle ring (red smash, white drive) with 0.1 m hysteresis and HUD names the armed shot. Safety-net auto basic only if moved/pressed in last 2 s, zero charge, off in ranked. Grades: perfect = release 0.04-0.20 s before contact after holding >=0.25 s; normal = still holding or early release (locks charge); mishit (weak, x3 wear) = press <0.10 s before contact, contact beyond 85% reach, or zero stamina. Lag: server stamps press/release with the same offset, credit capped at min(RTT/2, 0.12 s). Snap: mishits only, max 2%/hit, floor 25 raised to 40 after 3 mishits in 10 s.]
