import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision
import logging
import state/protocol
import youid/uuid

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

  AddRound

  GetCurrentround(process.Subject(Round))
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

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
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
      actor.continue(
        Model(
          ..model,
          state: State(
            ..state,
            current_round: Round(..current_round, messages: [
              #(name, message_text),
              ..current_round.messages
            ]),
          ),
        ),
      )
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

      actor.continue(
        Model(
          ..model,
          state: State(
            ..state,
            current_round: Round(
              ..current_round,
              candidates: dict.insert(
                current_round.candidates,
                uuid.v4(),
                candidate,
              ),
            ),
          ),
        ),
      )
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

      actor.continue(
        Model(
          ..model,
          state: State(
            current_round: Round(messages: [], candidates: dict.new()),
            past_rounds: [current_round, ..past_rounds],
          ),
        ),
      )
    }
    GetCurrentround(ret) -> {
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
  }
}

pub fn start(name: process.Name(Message)) {
  actor.new_with_initialiser(1000, fn(subj) {
    let selector =
      process.new_selector()
      |> process.select_monitors(fn(down) {
        let assert process.ProcessDown(pid:, ..) = down
        logging.log(logging.Debug, "Listener process went down, removing it")
        DeregsiterListener(pid)
      })
      |> process.select(subj)

    logging.log(logging.Info, "State actor started")

    Ok(
      actor.initialised(Model(
        state: State(
          current_round: Round(candidates: dict.new(), messages: []),
          past_rounds: [],
        ),
        listeners: dict.new(),
      ))
      |> actor.selecting(selector)
      |> actor.returning(subj),
    )
  })
  |> actor.named(name)
  |> actor.on_message(handler)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() { start(name) })
}
