import gleam/dict
import ranking
import state/state
import youid/uuid

fn candidate(name: String) -> state.Candidate {
  state.Candidate(name: name, drink_title: "Drink")
}

pub fn apply_order_reorders_candidates_test() {
  let a = #(uuid.v4(), candidate("A"))
  let b = #(uuid.v4(), candidate("B"))
  let c = #(uuid.v4(), candidate("C"))

  let ordered =
    ranking.apply_order([a, b, c], [
      uuid.to_string(c.0),
      uuid.to_string(a.0),
      uuid.to_string(b.0),
    ])

  assert ranking.ids(ordered)
    == [uuid.to_string(c.0), uuid.to_string(a.0), uuid.to_string(b.0)]
}

pub fn apply_order_ignores_unknown_ids_test() {
  let a = #(uuid.v4(), candidate("A"))
  let b = #(uuid.v4(), candidate("B"))

  let ordered = ranking.apply_order([a, b], [uuid.to_string(b.0), "not-a-uuid"])

  assert ranking.ids(ordered) == [uuid.to_string(b.0), uuid.to_string(a.0)]
}

pub fn merge_keeps_order_and_appends_new_candidates_test() {
  let a = #(uuid.v4(), candidate("A"))
  let b = #(uuid.v4(), candidate("B"))
  let c = #(uuid.v4(), candidate("C"))

  let merged = ranking.merge([b, a], dict.from_list([a, b, c]))

  assert ranking.ids(merged)
    == [uuid.to_string(b.0), uuid.to_string(a.0), uuid.to_string(c.0)]
}

pub fn merge_drops_removed_candidates_test() {
  let a = #(uuid.v4(), candidate("A"))
  let b = #(uuid.v4(), candidate("B"))

  let merged = ranking.merge([a, b], dict.from_list([b]))

  assert ranking.ids(merged) == [uuid.to_string(b.0)]
}

pub fn totals_sums_points_per_candidate_test() {
  let a = uuid.v4()
  let b = uuid.v4()

  let round =
    state.Round(
      candidates: dict.from_list([#(a, candidate("A")), #(b, candidate("B"))]),
      messages: [],
      votes: dict.from_list([
        #("Ada", dict.from_list([#(a, 1), #(b, 0)])),
        #("Bob", dict.from_list([#(a, 0), #(b, 1)])),
      ]),
      started: True,
    )

  let totals = ranking.totals(round)

  assert dict.get(totals, a) == Ok(1)
  assert dict.get(totals, b) == Ok(1)
}
