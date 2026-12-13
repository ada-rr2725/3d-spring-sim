# GAME_PLAN — v1

Pogo-ragdoll survival in a Tetris well. v1 exists to prove one thing: that surviving descending
pieces on a pogo stick is fun. Anything that does not prove that is cut.

**Scope note.** Gameplay geometry (well, cells, pieces) is generated from `Config`. CLAUDE.md's
"keep `Workspace` builds in Studio" rule governs handcrafted set dressing and `StarterGui` layout,
which stay in Studio. The two do not overlap.

---

## 1. Core loop

Lobby, mounted on the pogo, free practice, no stakes
→ intermission countdown
→ living players teleported into the well
→ deterministic pieces descend on an escalating schedule, each casting a ghost footprint on the
stack below it
→ survive by leaning, charging and bouncing
→ die by **crush** or **suffocation**; losing the pogo is a mobility setback, not death
→ dead players spectate: follow a player, or the full-well overview that nobody alive can see
→ round ends when ≤1 alive or the hard cap hits
→ brief crown, no scoreboard
→ back to lobby.

Thirty seconds in: you're bouncing in a well, a ghost outline appears on the stack under a
descending piece, you lean and overshoot, an arm snaps off against the wall, you're gripping
one-handed as the next ghost appears over you, and somewhere to your left another player is
flattened with a crunch.

Difficulty climbs linearly for the first ~90 s, then exponentially, so every round ends on its own.

---

## 2. State ownership

**Server — authoritative**
- Round phase and phase deadline
- Round seed and start tick
- Occupancy grid
- Alive/dead set
- Elimination verdicts and their cause
- Difficulty tier
- Spawns and teleports
- Remote rate limits

**Client — own simulation and presentation**
- Its own ragdoll physics (default network ownership of its own assembly)
- Input → lean torque, bounce charge/release, grip, via `InputAction`
- Its own limb-break threshold evaluation
- Orthographic follow camera; spectator follow and overview cameras
- HUD, touch controls, ghost telegraph rendering
- Local death prediction, reconciled to the server verdict
- Crush SFX/VFX, for itself and others

**Saved**
- Nothing. v1 has zero persistence. When it is added, key by `UserId`.

**Derived, never replicated**
- The piece sequence and the occupancy grid. Both sides compute them from `seed + tick`, so no grid
  state goes on the wire.

Pieces are **anchored and CFrame-driven**, so they never contend for network ownership with a
client-owned ragdoll. Crush is a **grid verdict with a scripted reaction**, never emergent physics —
a moving anchored block resolving overlap against a ragdoll ejects it unpredictably. Limb breaking
*is* emergent, evaluated locally by the owning client against its own joints.

---

## 3. CollectionService tags

| Tag | Attributes |
|---|---|
| `ArenaWell` | `Columns`, `Rows`, `CellSize`, `CorridorDepth` |
| `WellWall` | — (invisible corridor and side walls) |
| `TetrisPiece` | `ShapeId`, `SpawnTick`, `Column`, `Rotation` |
| `SettledCell` | `Cell` |
| `GhostIndicator` | `ShapeId`, `Column` |
| `Pogo` | `Mounted` |
| `PogoRider` | `Alive`, `Mounted`, `ArmsIntact`, `LegsIntact`, `DeathCause` |
| `BreakableJoint` | `BreakThreshold`, `Broken` |
| `ArenaSpawn` | `Column` |
| `LobbySpawn` | — |
| `SpectatorAnchor` | — (overview camera anchor) |
| `OutOfBounds` | — (reset volume for flung ragdolls) |
| `RoundState` | `Phase`, `PhaseEndsAt`, `Seed`, `StartTick`, `Tier` |

Tags and attributes only — no deep path lookups, no `ValueBase` trees.

---

## 4. `src/shared/Config` shape

Data-only `--!strict` modules returning flat tables of plain values, no functions, so every number
is tunable without touching logic. `init.luau` aggregates, deep-freezes, and exports the types.

```
src/shared/Config/
  init.luau        -- aggregate, deep freeze, type exports
  Grid.luau        -- columns, rows, cellSize, corridorDepth, originOffset
  Pieces.luau      -- shape cell tables (I/O/T/S/Z/J/L), rotations, spawn weights
  Difficulty.luau  -- ordered tiers: { atSeconds, fallInterval, simultaneousPieces }
  Movement.luau    -- bounceImpulse, chargeCurve, leanTorque, maxAngularVelocity, airControl, gripForce
  Ragdoll.luau     -- per-joint break thresholds, limb masses, damping, crush squash params
  Round.luau       -- intermission, roundHardCap, suffocationSeconds, playerCap, crownDuration
  Camera.luau      -- playOrthoSize, overviewOrthoSize, followDamping, headroomCells
```

`Difficulty.tiers` is an ordered list so the whole curve is readable and tunable in one place.
Remote definitions and validation live separately in `src/shared/Net.luau`.

---

## 5. Vertical slices

### 1. Pogo + ragdoll feel — no game
Flat lobby ground only. Permanent constraint ragdoll, spring-driven stick, grip constraints, lean
torque, bounce charge/release, emergent limb breaking, orthographic follow camera, `InputAction`
bindings for touch/KBM/gamepad.

*Studio first:* R15 avatars, `StarterPlayer.AvatarJointUpgrade` on,
`CharacterBreakJointsOnDeath` off, `Workspace.PlayerScriptsUseInputActionSystem` enabled.

**This slice is the project gate. If messing about on the pogo isn't fun with nothing to avoid,
stop here.**

### 2. Deterministic well
Well generated from `Config`. Piece sequence computed identically on server and client from
`seed + tick`. Pieces descend, lock to the grid, occupancy grid maintained, ghost footprint
rendered. No deaths yet. Proves the threat reads clearly and that determinism holds.

### 3. Elimination
Crush verdict from the grid plus the scripted squash reaction. Suffocation by 2D flood-fill to the
top of the well. Both arms broken → grip releases → pogo lost as a mobility setback. `OutOfBounds`
reset. Single-player survival now plays end to end.

### 4. Round loop + multiplayer
Lobby / intermission / active / post phases, teleports, player cap, spectating with follow-a-player
and the dead-only full-well overview, crown moment, no scoreboard. Proves the social loop.

### 5. Escalation, tuning, perf
Difficulty tier curve. Tuning pass on movement, ragdoll and difficulty at the player cap. Mobile
perf and latency validation. Proves it holds up at cap on a phone and that rounds end naturally.

### 6. Crush juice
Crush SFX through the Audio API (`AudioPlayer` → `Wire` → `AudioEmitter`), bone-crack particles,
camera shake, limb-detach VFX. Not cosmetic: hearing and seeing others get crushed is the emotional
payload of the core loop.

---

## Cut from v1

Upgrades, skill tree, unlockable pogos, double-pogo, cosmetics, event items, weather and theme
systems, glitchy teleporting blocks, trading, leaderboards, second maps, monetization, analytics,
all persistence, and tiered-pogo rules for bouncing without legs.
