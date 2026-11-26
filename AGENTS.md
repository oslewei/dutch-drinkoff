## Project Overview

`dutch_drinkoff` is a Gleam (Erlang target) web app for running a live drink-off:
a host uses an admin dashboard to add candidates (name + drink title) and start
rounds, while participants log in by name on the voter page and post messages
that are broadcast in real time.

### Stack

- **Gleam 1.19.x, Erlang target** — shipped with `gleam export erlang-shipment`.
- **Mist** — HTTP server and WebSocket handling.
- **Lustre** — UI via `lustre/server_component` (server-rendered components).
- **gleam_otp / gleam_erlang** — supervision trees, actors, `factory_supervisor`.
- **gleam_http, gleam_json** — request/response types and JSON framing.
- **youid** — UUIDs for candidate keys.
- **storail** — on-disk JSON persistence of the state (default `storage/`,
  git-ignored); configured in `src/state/state.gleam`.
- **gleeunit + simplifile** — test runner and file assertions.

### Layout

- `src/dutch_drinkoff.gleam` — entry point: supervisor tree (state + voter/admin/viewer
  factories), Mist routes, HTML shell, static file serving.
- `src/state/state.gleam` — central `state` actor holding current round (with
  its `started` flag), past rounds, candidates, messages, votes, and registered
  listeners; broadcasts `StateChanged` to them and monitors listeners for
  cleanup. Loads the saved state from `storage/` at startup and writes it back
  after every change.
- `src/state/protocol.gleam` — listener notification message type.
- `src/user/voter.gleam` — voter Lustre app: name login, a waiting message
  until the round starts, ranked-choice candidate list (keyed, drag to reorder),
  message feed.
- `src/ranking.gleam` — pure helpers that merge the shared candidate set into a
  voter's ranking and apply a reordered list of ids.
- `priv/draggable.js` — pointer-based sortable module for the ranked list; moves
  DOM nodes and emits a `candidate-order` event that the server component decodes.
- `src/user/admin.gleam` — admin Lustre app: login (hard-coded `admin` /
  `password`), candidate and round management (create a round, add candidates,
  then start it), and a past-rounds history showing each round's candidates,
  messages, and vote count.
- `src/user/viewer.gleam` — read-only viewer Lustre app: shows the current round
  and candidates as a div-based bar chart of their aggregated points from all
  saved votes.
- `src/voter_socket.gleam`, `src/admin_socket.gleam`, `src/viewer_socket.gleam` —
  Mist WebSocket glue: start a Lustre runtime per connection from the factory
  and bridge frames ↔ runtime messages.
- `priv/main.css` — stylesheet.
- `test/` — gleeunit tests; `.github/workflows/test.yml` runs deps download,
  tests, and format check.

### Routes

| Route | Purpose |
| --- | --- |
| `GET /` | Voter HTML shell (server component on `/ws`) |
| `GET /admin` | Admin HTML shell (server component on `/admin/ws`) |
| `GET /viewer` | Viewer HTML shell (server component on `/viewer/ws`) |
| `GET /ws` | Voter WebSocket |
| `GET /admin/ws` | Admin WebSocket |
| `GET /viewer/ws` | Viewer WebSocket |
| `GET /main.css` | Stylesheet |
| `GET /lustre/runtime.mjs` | Lustre client runtime |

### Commands

```sh
gleam run                        # start server (localhost:4000)
gleam test                       # run gleeunit tests
gleam format src test            # format
gleam export erlang-shipment     # build release (see Dockerfile)
```

### Conventions

- All shared state goes through the `state` actor; UIs register a listener
  subject and re-query with `state.GetCurrentround` on `StateChanged`.
- State is persisted as one JSON object at
  `storage/data/state/dutch_drinkoff.json`; a load failure is logged and the
  actor starts empty, and write failures are logged as errors.
- Voter rankings live in the voter component model; `ranking.merge` reconciles
  them with added/removed candidates, and drags send a `candidate-order` event
  decoded by the server component (`priv/draggable.js`).
- Votes are stored per round as `Dict(voter_name, Dict(candidate_id, score))`.
  A ranking of N candidates scores `N-1` down to `0`; voters save explicitly
  with the "Save ranking" button. Adding candidates after votes are cast leaves
  those older score sets on the previous scale.
- Rounds start unstarted (`Round.started = false`). The admin adds candidates and
  presses "Start round" (`StartRound`); voters see a waiting message until then
  and `CastVote` is ignored while unstarted. "New round" archives the current
  round and creates a fresh unstarted one.
- Voter name persists in `localStorage` and is re-seeded by a client `voter-name`
  custom event.
- Admin credentials are hard-coded constants in `src/user/admin.gleam`.
- The viewer ranks candidates by their summed scores (`ranking.totals`) and
  treats candidates with no votes as zero. Its bar chart is plain HTML/CSS:
  each bar's height is a percentage of the highest score, with a 2% minimum for
  non-zero scores.
- Logging uses the `logging` package (`logging.log`); `panic` is used for invalid
  model/message combinations.

## Use the Gleam Core Libraries

When writing Gleam code, prefer the official Gleam core libraries over implementing functionality yourself or introducing alternative dependencies.

The Gleam core team maintains a collection of packages intended to provide a shared foundation for Gleam applications and libraries.

### Official Core Libraries

Prefer these packages when their functionality is relevant:

- `gleam_stdlib` — Standard library functionality, including collections, strings, integers, floats, results, options, and other fundamental types.
- `gleam_time` — Date, time, timestamp, and duration functionality.
- `gleam_json` — JSON encoding, decoding, and manipulation.
- `gleam_http` — HTTP request and response types and utilities.
- `gleam_erlang` — Erlang interoperability.
- `gleam_otp` — OTP and BEAM application framework functionality.
- `gleam_javascript` — JavaScript interoperability.

### Rules

1. **Prefer existing functionality.** Before implementing a utility, data structure, or abstraction, check whether an official Gleam core library already provides it.

2. **Do not reinvent core functionality.** Never introduce custom implementations of functionality already provided by the core libraries without a compelling technical reason.

3. **Reuse established types.** Prefer types provided by the core libraries over introducing equivalent custom types.

4. **Avoid unnecessary dependencies.** If an official core library already provides the required functionality, do not introduce another dependency solely to obtain that functionality.

5. **Maintain compatibility.** Using the core libraries helps ensure that different Gleam packages share compatible types and interfaces.

### Example

**Incorrect: Reimplementing an existing type**

```gleam
pub type Timestamp {
  Timestamp(seconds: Int)
}
```

**Correct: Using the official time library**

```gleam
import gleam/time/timestamp.{type Timestamp}

pub fn get_timestamp() -> Timestamp {
  timestamp.now()
}
```

The example is illustrative; use the actual API exposed by the installed library version.

### Decision Process

Before implementing functionality:

1. Identify the functionality required.
2. Check whether `gleam_stdlib` or another official Gleam core library provides it.
3. If it exists, use the existing implementation and types.
4. Only implement custom functionality when the core libraries do not satisfy the requirements.

**General principle:** Do not duplicate functionality that already exists in the Gleam core libraries. Reuse the shared ecosystem instead.
