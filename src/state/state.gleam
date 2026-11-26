import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision
import gleam/result
import gleam/string
import logging
import state/protocol
import storail
import youid/uuid

/// Directory that the state is persisted into. Contains the `data` and
/// `temporary` directories created by Stóráil.
pub const storage_path = "storage"

const collection_name = "state"

const state_id = "dutch_drinkoff"

pub type Model {
  // #(name, value)
  Model(
    state: State,
    listeners: dict.Dict(process.Pid, process.Subject(protocol.StateChanged)),
  )
}

pub type Candidate {
  Candidate(
    // this needs a description and stuff
    name: String,
    drink_title: String,
  )
}

pub type Round {
  Round(
    candidates: dict.Dict(uuid.Uuid, Candidate),
    messages: List(#(String, String)),
    votes: dict.Dict(String, dict.Dict(uuid.Uuid, Int)),
    started: Bool,
  )
}

pub type State {
  State(
    // this is just for comments for now
    current_round: Round,
    past_rounds: List(Round),
  )
}

pub type Message {
  RegisterListener(process.Pid, process.Subject(protocol.StateChanged))
  DeregsiterListener(process.Pid)

  AddMessage(#(String, String))

  AddCandidate(name: String, drink_title: String)

  CastVote(voter: String, ranking: List(uuid.Uuid))

  AddRound

  StartRound

  GetCurrentRound(process.Subject(Round))

  GetState(process.Subject(State))
}

fn candidate_to_json(candidate: Candidate) -> json.Json {
  json.object([
    #("name", json.string(candidate.name)),
    #("drink_title", json.string(candidate.drink_title)),
  ])
}

fn candidate_decoder() -> decode.Decoder(Candidate) {
  use name <- decode.field("name", decode.string)
  use drink_title <- decode.field("drink_title", decode.string)
  decode.success(Candidate(name:, drink_title:))
}

fn message_to_json(message: #(String, String)) -> json.Json {
  let #(author, text) = message
  json.array([author, text], json.string)
}

fn message_decoder() -> decode.Decoder(#(String, String)) {
  decode.then(decode.list(decode.string), fn(message) {
    case message {
      [author, text] -> decode.success(#(author, text))
      _ -> decode.failure(#("", ""), "message of [author, text]")
    }
  })
}

fn votes_to_json(
  votes: dict.Dict(String, dict.Dict(uuid.Uuid, Int)),
) -> json.Json {
  votes
  |> dict.to_list
  |> list.map(fn(entry) {
    let #(voter, scores) = entry

    let scores =
      scores
      |> dict.to_list
      |> list.map(fn(score) {
        let #(id, value) = score
        #(uuid.to_string(id), json.int(value))
      })

    #(voter, json.object(scores))
  })
  |> json.object
}

fn decode_scores(
  scores: dict.Dict(String, Int),
) -> Result(dict.Dict(uuid.Uuid, Int), Nil) {
  scores
  |> dict.to_list
  |> list.try_map(fn(entry) {
    let #(id, value) = entry
    use id <- result.try(uuid.from_string(id))
    Ok(#(id, value))
  })
  |> result.map(dict.from_list)
}

fn scores_decoder() -> decode.Decoder(dict.Dict(uuid.Uuid, Int)) {
  decode.then(decode.dict(decode.string, decode.int), fn(scores) {
    case decode_scores(scores) {
      Ok(scores) -> decode.success(scores)
      Error(Nil) -> decode.failure(dict.new(), "candidate id (UUID)")
    }
  })
}

fn votes_decoder() -> decode.Decoder(
  dict.Dict(String, dict.Dict(uuid.Uuid, Int)),
) {
  decode.dict(decode.string, scores_decoder())
}

fn round_to_json(round: Round) -> json.Json {
  let candidates =
    round.candidates
    |> dict.to_list
    |> list.map(fn(entry) {
      let #(id, candidate) = entry
      #(uuid.to_string(id), candidate_to_json(candidate))
    })

  json.object([
    #("candidates", json.object(candidates)),
    #("messages", json.array(round.messages, message_to_json)),
    #("votes", votes_to_json(round.votes)),
    #("started", json.bool(round.started)),
  ])
}

fn decode_candidates(
  candidates: dict.Dict(String, Candidate),
) -> Result(dict.Dict(uuid.Uuid, Candidate), Nil) {
  candidates
  |> dict.to_list
  |> list.try_map(fn(entry) {
    let #(id, candidate) = entry
    use id <- result.try(uuid.from_string(id))
    Ok(#(id, candidate))
  })
  |> result.map(dict.from_list)
}

fn candidates_decoder() -> decode.Decoder(dict.Dict(uuid.Uuid, Candidate)) {
  decode.then(decode.dict(decode.string, candidate_decoder()), fn(candidates) {
    case decode_candidates(candidates) {
      Ok(candidates) -> decode.success(candidates)
      Error(Nil) -> decode.failure(dict.new(), "candidate id (UUID)")
    }
  })
}

fn round_decoder() -> decode.Decoder(Round) {
  use candidates <- decode.field("candidates", candidates_decoder())
  use messages <- decode.field("messages", decode.list(message_decoder()))
  use votes <- decode.optional_field("votes", dict.new(), votes_decoder())
  // Rounds saved before the started flag existed were already in play.
  use started <- decode.optional_field("started", True, decode.bool)
  decode.success(Round(candidates:, messages:, votes:, started:))
}

fn state_to_json(state: State) -> json.Json {
  json.object([
    #("current_round", round_to_json(state.current_round)),
    #("past_rounds", json.array(state.past_rounds, round_to_json)),
  ])
}

fn state_decoder() -> decode.Decoder(State) {
  use current_round <- decode.field("current_round", round_decoder())
  use past_rounds <- decode.field("past_rounds", decode.list(round_decoder()))
  decode.success(State(current_round:, past_rounds:))
}

fn collection(storage_path: String) -> storail.Collection(State) {
  storail.Collection(
    name: collection_name,
    to_json: state_to_json,
    decoder: state_decoder(),
    config: storail.Config(storage_path:),
  )
}

fn key(storage_path: String) -> storail.Key(State) {
  storail.key(collection(storage_path), state_id)
}

/// Write the state to disk, replacing any previously saved state.
pub fn save(
  storage_path: String,
  state: State,
) -> Result(Nil, storail.StorailError) {
  storail.write(key(storage_path), state)
}

/// Read the saved state from disk, if there is one.
pub fn load(
  storage_path: String,
) -> Result(Option(State), storail.StorailError) {
  storail.optional_read(key(storage_path))
}

fn empty_state() -> State {
  State(
    current_round: Round(
      candidates: dict.new(),
      messages: [],
      votes: dict.new(),
      started: False,
    ),
    past_rounds: [],
  )
}

/// Convert a ranking (best first) into scores: the top candidate gets
/// `candidate_count - 1` points and the bottom gets 0. Ids that are not
/// candidates in the round are ignored.
fn score_ranking(
  candidates: dict.Dict(uuid.Uuid, Candidate),
  ranking: List(uuid.Uuid),
) -> dict.Dict(uuid.Uuid, Int) {
  let candidate_count = dict.size(candidates)

  ranking
  |> list.filter(fn(id) { dict.has_key(candidates, id) })
  |> list.index_map(fn(id, index) { #(id, candidate_count - 1 - index) })
  |> dict.from_list
}

fn persist(storage_path: String, state: State) -> Nil {
  case save(storage_path, state) {
    Ok(Nil) -> Nil
    Error(error) ->
      logging.log(
        logging.Error,
        "Failed to save state: " <> string.inspect(error),
      )
  }
}

fn notify_listeners(model: Model) {
  logging.log(
    logging.Debug,
    "Broadcasting state change to "
      <> int.to_string(dict.size(model.listeners))
      <> " listener(s)",
  )

  dict.each(model.listeners, fn(_k, v) {
    process.send(v, protocol.Statechanged)
  })
}

fn handler(
  storage_path: String,
  model: Model,
  message: Message,
) -> actor.Next(Model, Message) {
  let Model(state:, listeners:) = model
  let State(current_round:, past_rounds:) = state

  case message {
    RegisterListener(pid, voter) -> {
      let _monitor = process.monitor(pid)
      let listeners = dict.insert(listeners, pid, voter)

      logging.log(
        logging.Debug,
        "Registered listener, "
          <> int.to_string(dict.size(listeners))
          <> " listener(s) connected",
      )

      actor.continue(Model(..model, listeners:))
    }
    DeregsiterListener(pid) -> {
      let remaining = dict.delete(listeners, pid)

      logging.log(
        logging.Debug,
        "Removed listener, "
          <> int.to_string(dict.size(remaining))
          <> " listener(s) connected",
      )

      actor.continue(Model(..model, listeners: remaining))
    }
    AddMessage(#(name, message_text)) -> {
      logging.log(logging.Info, "New message from " <> name)

      notify_listeners(model)

      let new_state =
        State(
          ..state,
          current_round: Round(..current_round, messages: [
            #(name, message_text),
            ..current_round.messages
          ]),
        )
      persist(storage_path, new_state)

      actor.continue(Model(..model, state: new_state))
    }
    AddCandidate(name:, drink_title:) -> {
      logging.log(
        logging.Info,
        "Added new candidate \""
          <> name
          <> "\" with drink \""
          <> drink_title
          <> "\"",
      )
      notify_listeners(model)

      let candidate = Candidate(name:, drink_title:)

      let new_state =
        State(
          ..state,
          current_round: Round(
            ..current_round,
            candidates: dict.insert(
              current_round.candidates,
              uuid.v4(),
              candidate,
            ),
          ),
        )
      persist(storage_path, new_state)

      actor.continue(Model(..model, state: new_state))
    }

    StartRound -> {
      logging.log(logging.Info, "Round started")

      notify_listeners(model)

      let new_state =
        State(..state, current_round: Round(..current_round, started: True))
      persist(storage_path, new_state)

      actor.continue(Model(..model, state: new_state))
    }

    CastVote(voter:, ranking:) -> {
      case current_round.started {
        False -> {
          logging.log(
            logging.Warning,
            "Ignored vote from \"" <> voter <> "\": the round has not started",
          )

          actor.continue(model)
        }
        True -> {
          let scores = score_ranking(current_round.candidates, ranking)

          logging.log(
            logging.Info,
            "Vote recorded for \""
              <> voter
              <> "\" over "
              <> int.to_string(dict.size(scores))
              <> " candidate(s)",
          )

          notify_listeners(model)

          let new_state =
            State(
              ..state,
              current_round: Round(
                ..current_round,
                votes: dict.insert(current_round.votes, voter, scores),
              ),
            )
          persist(storage_path, new_state)

          actor.continue(Model(..model, state: new_state))
        }
      }
    }

    AddRound -> {
      logging.log(
        logging.Info,
        "Starting new round, "
          <> int.to_string(dict.size(current_round.candidates))
          <> " candidate(s) in the previous round, "
          <> int.to_string(list.length(past_rounds) + 1)
          <> " past round(s)",
      )
      notify_listeners(model)

      let new_state =
        State(
          current_round: Round(
            messages: [],
            candidates: dict.new(),
            votes: dict.new(),
            started: False,
          ),
          past_rounds: [current_round, ..past_rounds],
        )
      persist(storage_path, new_state)

      actor.continue(Model(..model, state: new_state))
    }
    GetCurrentRound(ret) -> {
      logging.log(
        logging.Debug,
        "Current round requested, "
          <> int.to_string(dict.size(current_round.candidates))
          <> " candidate(s) and "
          <> int.to_string(list.length(current_round.messages))
          <> " message(s)",
      )

      process.send(ret, model.state.current_round)
      actor.continue(model)
    }
    GetState(ret) -> {
      logging.log(
        logging.Debug,
        "Full state requested, "
          <> int.to_string(list.length(past_rounds))
          <> " past round(s)",
      )

      process.send(ret, model.state)
      actor.continue(model)
    }
  }
}

pub fn start(name: process.Name(Message), storage_path: String) {
  actor.new_with_initialiser(1000, fn(subj) {
    let selector =
      process.new_selector()
      |> process.select_monitors(fn(down) {
        let assert process.ProcessDown(pid:, ..) = down
        logging.log(logging.Debug, "Listener process went down, removing it")
        DeregsiterListener(pid)
      })
      |> process.select(subj)

    let state = case load(storage_path) {
      Ok(Some(saved)) -> {
        logging.log(logging.Info, "Loaded saved state from " <> storage_path)
        saved
      }
      Ok(None) -> {
        logging.log(
          logging.Info,
          "No saved state found in " <> storage_path <> ", starting fresh",
        )
        empty_state()
      }
      Error(error) -> {
        logging.log(
          logging.Error,
          "Failed to load saved state: " <> string.inspect(error),
        )
        empty_state()
      }
    }

    logging.log(logging.Info, "State actor started")

    Ok(
      actor.initialised(Model(state:, listeners: dict.new()))
      |> actor.selecting(selector)
      |> actor.returning(subj),
    )
  })
  |> actor.named(name)
  |> actor.on_message(fn(model, message) {
    handler(storage_path, model, message)
  })
  |> actor.start
}

pub fn supervised(name: process.Name(Message), storage_path: String) {
  supervision.worker(fn() { start(name, storage_path) })
}
