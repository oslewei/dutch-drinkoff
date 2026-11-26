import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import state/state
import youid/uuid

pub fn save_and_load_state_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()

  let state =
    state.State(
      current_round: state.Round(
        candidates: dict.from_list([
          #(uuid.v4(), state.Candidate(name: "Ada", drink_title: "Gin tonic")),
        ]),
        messages: [#("Ada", "Cheers!")],
      ),
      past_rounds: [
        state.Round(candidates: dict.new(), messages: [#("Bob", "Round one")]),
      ],
    )

  let assert Ok(Nil) = state.save(storage_path, state)
  let assert Ok(Some(loaded)) = state.load(storage_path)
  assert loaded == state
}

pub fn load_missing_state_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()

  let assert Ok(None) = state.load(storage_path)
}

pub fn actor_persists_candidates_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let name = process.new_name("dutch_drinkoff_test_state")

  let assert Ok(actor) = state.start(name, storage_path)

  process.send(actor.data, state.AddCandidate(name: "Ada", drink_title: "Gin"))

  // Wait for the message to be handled before reading the file back.
  let _current_round =
    process.named_subject(name)
    |> process.call_forever(state.GetCurrentround)

  let assert Ok(Some(saved)) = state.load(storage_path)
  let assert [candidate] = dict.values(saved.current_round.candidates)
  assert candidate == state.Candidate(name: "Ada", drink_title: "Gin")
}

pub fn actor_get_state_includes_past_rounds_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let name = process.new_name("dutch_drinkoff_test_state_rounds")

  let assert Ok(actor) = state.start(name, storage_path)

  process.send(actor.data, state.AddCandidate(name: "Ada", drink_title: "Gin"))
  process.send(actor.data, state.AddRound)

  // Wait for the messages to be handled before querying the state.
  let full_state =
    process.named_subject(name)
    |> process.call_forever(state.GetState)

  let assert [past_round] = full_state.past_rounds
  let assert [candidate] = dict.values(past_round.candidates)
  assert candidate == state.Candidate(name: "Ada", drink_title: "Gin")
  assert dict.is_empty(full_state.current_round.candidates)
  assert list.is_empty(full_state.current_round.messages)

  let assert Ok(Some(saved)) = state.load(storage_path)
  assert saved == full_state
}
