import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import simplifile
import state/state
import youid/uuid

pub fn save_and_load_state_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let candidate_id = uuid.v4()

  let state =
    state.State(
      current_round: state.Round(
        candidates: dict.from_list([
          #(
            candidate_id,
            state.Candidate(name: "Ada", drink_title: "Gin tonic"),
          ),
        ]),
        messages: [#("Ada", "Cheers!")],
        votes: dict.from_list([
          #("Ada", dict.from_list([#(candidate_id, 0)])),
        ]),
        started: True,
      ),
      past_rounds: [
        state.Round(
          candidates: dict.new(),
          messages: [#("Bob", "Round one")],
          votes: dict.new(),
          started: True,
        ),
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

pub fn load_state_without_votes_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let data_path = storage_path <> "/data/state"

  let assert Ok(Nil) = simplifile.create_directory_all(data_path)
  let assert Ok(Nil) =
    simplifile.write(
      to: data_path <> "/dutch_drinkoff.json",
      contents: "{\"current_round\":{\"candidates\":{},\"messages\":[]},\"past_rounds\":[]}",
    )

  let assert Ok(Some(loaded)) = state.load(storage_path)
  assert dict.is_empty(loaded.current_round.votes)
  assert loaded.current_round.started
  assert list.is_empty(loaded.past_rounds)
}

pub fn actor_persists_candidates_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let name = process.new_name("dutch_drinkoff_test_state")

  let assert Ok(actor) = state.start(name, storage_path)

  process.send(actor.data, state.AddCandidate(name: "Ada", drink_title: "Gin"))

  // Wait for the message to be handled before reading the file back.
  let _current_round =
    process.named_subject(name)
    |> process.call_forever(state.GetCurrentRound)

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

pub fn actor_records_ranked_votes_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let name = process.new_name("dutch_drinkoff_test_state_votes")

  let assert Ok(actor) = state.start(name, storage_path)

  process.send(actor.data, state.AddCandidate(name: "Ada", drink_title: "Gin"))
  process.send(actor.data, state.AddCandidate(name: "Bob", drink_title: "Beer"))

  let round =
    process.named_subject(name)
    |> process.call_forever(state.GetCurrentRound)

  let ids = dict.keys(round.candidates)
  let assert Ok(top) = list.first(ids)
  let assert Ok(bottom) = list.first(list.drop(ids, 1))

  // Votes are ignored until the round has been started.
  process.send(actor.data, state.CastVote("Voter", [top, bottom]))
  let before_start =
    process.named_subject(name)
    |> process.call_forever(state.GetState)
  assert dict.is_empty(before_start.current_round.votes)

  process.send(actor.data, state.StartRound)
  process.send(actor.data, state.CastVote("Voter", [top, bottom]))

  let updated =
    process.named_subject(name)
    |> process.call_forever(state.GetState)

  let assert Ok(scores) = dict.get(updated.current_round.votes, "Voter")
  assert dict.get(scores, top) == Ok(1)
  assert dict.get(scores, bottom) == Ok(0)

  let assert Ok(Some(saved)) = state.load(storage_path)
  assert saved == updated
}

pub fn actor_start_round_test() {
  let storage_path = "/tmp/opencode/dutch_drinkoff_state_" <> uuid.v4_string()
  let name = process.new_name("dutch_drinkoff_test_state_start")

  let assert Ok(actor) = state.start(name, storage_path)

  let initial =
    process.named_subject(name)
    |> process.call_forever(state.GetState)
  assert initial.current_round.started == False

  process.send(actor.data, state.StartRound)
  let started =
    process.named_subject(name)
    |> process.call_forever(state.GetState)
  assert started.current_round.started

  process.send(actor.data, state.AddRound)
  let next =
    process.named_subject(name)
    |> process.call_forever(state.GetState)

  assert next.current_round.started == False
  let assert [past] = next.past_rounds
  assert past.started
}
