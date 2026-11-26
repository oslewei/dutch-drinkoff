import youid/uuid
import gleam/dict
import gleam/erlang/process
import gleam/otp/actor
import gleam/otp/supervision
import state/protocol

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

      actor.continue(
        Model(..model, listeners: dict.insert(listeners, pid, voter)),
      )
    }
    DeregsiterListener(pid) ->
      actor.continue(Model(..model, listeners: dict.delete(listeners, pid)))
    AddMessage(message) -> {
      notify_listeners(model)
      actor.continue(
        Model(
          ..model,
          state: State(..state, current_round: Round(..current_round, messages: [message, ..current_round.messages])),
        ),
      )
    }
    AddCandidate(name:, drink_title:) -> {
      echo "Added new candidate: " <> name
      notify_listeners(model)

      let candidate = Candidate(name:, drink_title:)

      actor.continue(
        Model(
          ..model,
          state: State(..state,
            current_round: Round(
              ..current_round,
              candidates: dict.insert(current_round.candidates, uuid.v4(), candidate)
            ),
          ),
        ),
      )
    }

    AddRound -> {
      notify_listeners(model)

      actor.continue(
        Model(
          ..model,
          state: State(
            current_round: Round(
              messages: [],
              candidates: dict.new()
            ),
            past_rounds: [current_round, ..past_rounds]
          ),
        ),
      )
    }
    GetCurrentround(ret) -> {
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
        DeregsiterListener(pid)
      })
      |> process.select(subj)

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
