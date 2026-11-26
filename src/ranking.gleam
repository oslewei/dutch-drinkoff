//// Helpers for keeping a voter's ranked-choice ordering in sync with the
//// shared state actor.
////
//// A ranked list is a list of `#(candidate_id, candidate)` pairs. The list
//// order is the voter's ranking: first item is their first choice.

import gleam/set
import gleam/dict
import gleam/list
import gleam/result
import gleam/string
import state/state
import youid/uuid

pub type Ranked =
  List(#(uuid.Uuid, state.Candidate))

fn candidate_ids(candidates: Ranked) -> set.Set(uuid.Uuid) {
  candidates
  |> list.map(fn(entry) {
    let #(id, _) = entry
    id
  })
  |> set.from_list
}

/// Merge the latest candidates from the state actor into the voter's existing
/// ranking:
///
/// - Candidates that still exist keep their current position (and pick up any
///   updated name or drink title).
/// - Candidates that were removed from the round are dropped.
/// - New candidates are appended, sorted by name so the initial order is stable.
///
pub fn merge(
  current: Ranked,
  latest: dict.Dict(uuid.Uuid, state.Candidate),
) -> Ranked {
  let kept =
    current
    |> list.filter_map(fn(entry) {
      let #(id, _) = entry
      dict.get(latest, id)
      |> result.map(fn(candidate) { #(id, candidate) })
    })

  let kept_ids = candidate_ids(kept)

  let added =
    latest
    |> dict.to_list
    |> list.filter(fn(entry) {
      let #(id, _) = entry
      !set.contains(kept_ids, id)
    })
    |> list.sort(fn(a, b) {
      let #(_, a) = a
      let #(_, b) = b
      string.compare(a.name, b.name)
    })

  list.append(kept, added)
}

/// Reorder candidates to match the given list of candidate ids.
///
/// Unknown ids are ignored, and candidates missing from the list are appended
/// so a stale client event can never make candidates disappear.
///
pub fn apply_order(candidates: Ranked, ids: List(String)) -> Ranked {
  let by_id =
    candidates
    |> list.map(fn(entry) {
      let #(id, candidate) = entry
      #(uuid.to_string(id), #(id, candidate))
    })
    |> dict.from_list

  let ordered = list.filter_map(ids, dict.get(by_id, _))
  let ordered_ids = candidate_ids(ordered)

  let missing =
    candidates
    |> list.filter(fn(entry) {
      let #(id, _) = entry
      !set.contains(ordered_ids, id)
    })

  list.append(ordered, missing)
}

/// The candidate ids in their current order, as strings for the client.
///
pub fn ids(candidates: Ranked) -> List(String) {
  list.map(candidates, fn(entry) {
    let #(id, _) = entry
    uuid.to_string(id)
  })
}

/// Total points per candidate across every saved vote in the round.
///
/// Candidates that no one has voted for are not included; callers should treat
/// them as zero.
///
pub fn totals(round: state.Round) -> dict.Dict(uuid.Uuid, Int) {
  round.votes
  |> dict.to_list
  |> list.fold(dict.new(), fn(totals, entry) {
    let #(_voter, scores) = entry

    dict.fold(scores, totals, fn(totals, id, score) {
      let total = dict.get(totals, id) |> result.unwrap(0)
      dict.insert(totals, id, total + score)
    })
  })
}
