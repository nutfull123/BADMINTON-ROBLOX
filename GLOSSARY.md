# Badminton

An original badminton game: players move around a court and hit a shuttle with shots until a rally ends.

## Hitting

**Shot**:
One kind of hit a player can make: basic, smash, jump smash, drop, clear, net shot, short serve or long serve.
The set of shots is fixed; controls only decide how a player asks for one.
_Avoid_: Stroke, move, attack

**Basic shot**:
A flat, simple hit played on the forehand or backhand side.
_Avoid_: Normal hit, tap shot

**Forehand / Backhand**:
The side of the body a shot is hit on: forehand on the racket hand's side, backhand on the other. The wrong side gives a weak shot.
_Avoid_: Left/right swing

**Charge**:
How much power a power shot carries, built up by preparing it before contact and capped when the player is tired.
_Avoid_: Power level, wind-up

**Power shot**:
A shot that carries charge: the smash (and jump smash), clear and both serves. A basic drive, drop or net shot has
no charge, so holding its button costs no speed or stamina.
_Avoid_: Charged shot, strong shot

**Contact**:
The moment the racket meets the shuttle; a shot only happens at contact.
_Avoid_: Impact, touch

**Shot button**:
One of the three ways to ask for a shot: Attack, Soft or Lift. Which shot it makes depends on where the shuttle is
at contact (above the head or lower, front court or not) and on whether it is a serve.
_Avoid_: Shot key, hit button

**Attack**:
The shot button for a smash (a jump smash when airborne) on a shuttle above the head, or a basic drive below it;
on a serve it plays a long serve.
_Avoid_: Smash button, hard hit

**Soft**:
The shot button for a drop, or a net shot when contact is in the front court below the net tape; on a serve it
plays a short serve.
_Avoid_: Drop button, touch shot

**Lift**:
The shot button for a clear, played underhand when the shuttle is low; on a serve it plays a long serve.
_Avoid_: Clear button, lob

**Armed shot**:
The shot a player has prepared by holding a shot button; it is played automatically at contact with the charge
built so far.
_Avoid_: Queued shot, pending swing

**Shot switch**:
Changing the armed shot to another shot button before contact; the charge carries over, and a switch made too
close to contact is a mishit. It is how a player disguises a shot.
_Avoid_: Feint button, cancel

**Placement**:
Where a shot goes left or right on the other side: across the court or straight, chosen by the direction the
player leans when the shot is played.
_Avoid_: Aim, direction input

**Auto-return**:
The gentle basic drive the game plays for an active player who has armed nothing when the shuttle reaches them;
never in ranked.
_Avoid_: Auto-hit, AI assist

**Timing grade**:
How well a shot was timed: perfect (released just before contact after a real hold), normal (held through contact
or released early), or mishit (armed too late, reached at the edge, or out of stamina).
_Avoid_: Hit quality, accuracy

**Perfect cue**:
The green ring on the incoming shuttle and the green zone of the timing marker: a release while it shows is graded
perfect. It is placed from what the player sees, not from the server clock.
_Avoid_: Timing light, perfect flash

**Mishit**:
A badly timed or badly reached contact: a weak shot that wears the string three times as fast and can snap it.
_Avoid_: Frame hit, bad hit, แป้ก (in code and docs)

**Dive**:
A lunge toward a shuttle that is out of reach, which can lift it back over the net.
_Avoid_: Slide, jump

## Play

**Rally**:
The exchange of shots from a serve until the shuttle lands or a fault ends it.
_Avoid_: Point (a point is what a rally earns)

**Serve**:
The first shot of a rally, played short or long from a service court.
_Avoid_: Service hit

## Gear and places

**Bag**:
Everything a player owns to play with: rackets, shoes, socks and kits. Three of the rackets sit in the match slots.
_Avoid_: Inventory, backpack, locker

**Match slots**:
The three rackets taken onto court: the main racket and two spares. The main racket is the one in hand.
_Avoid_: Loadout

**Held racket**:
The main racket, carried in the character's hand everywhere, on court and off.
_Avoid_: Tool, equipped item

**Kit**:
The shirt and shorts a player wears on court. It changes looks only.
_Avoid_: Outfit, uniform, jersey

**Socks**:
Worn on court with the kit. They change looks only.

**Shoes**:
Worn on court. They change how a player moves and tires, and can be levelled up.
_Avoid_: Sneakers, boots

**Stamina**:
A player's energy within a session. Charging, jumping and diving use it; it refills while resting and between
rallies. Low stamina slows the player and caps the charge.
_Avoid_: Energy, health

**Fatigue**:
Tiredness that builds while running at full speed and slows how fast stamina refills. It fades when the player stands
still and between rallies, and never carries over to another session.
_Avoid_: Exhaustion

**Academy**:
The building in town where players take lessons with a coach.
_Avoid_: School, tutorial

**Lesson**:
A guided exercise at the academy, in one of three levels, earning up to three stars.
_Avoid_: Drill (drills are the eight practice exercises on the court pads), mission

**Star**:
The grade of a lesson: one for passing, two more for playing it well.
_Avoid_: Medal, score

**Certificate**:
Earned by getting at least one star on every lesson of a level.
_Avoid_: Badge, trophy

**Outdoor court**:
A walk-on court in the park where anyone can join free play.
_Avoid_: Street court, public court

**Free play**:
Rallies with no score, no rewards and no wear on gear.
_Avoid_: Casual match, friendly
