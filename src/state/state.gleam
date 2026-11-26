import gleam/dict
import gleam/erlang/process
import gleam/http/cookie
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision
import gleam/set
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

pub type State {
  State(
    // this is just for comments for now
    messages: List(#(String, String)),
    candidates: dict.Dict(uuid.Uuid, Candidate),
  )
}

pub type Message {
  RegisterListener(process.Pid, process.Subject(protocol.StateChanged))
  DeregsiterListener(process.Pid)

  AddMessage(#(String, String))

  AddCandidate(name: String, drink_title: String)

  GetState(process.Subject(State))
  SetState(State)
}

fn notify_listeners(model: Model) {
  dict.each(model.listeners, fn(_k, v) {
    process.send(v, protocol.Statechanged)
  })
}

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
  let Model(state:, listeners:) = model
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
          state: State(..state, messages: [message, ..state.messages]),
        ),
      )
    }
    AddCandidate(name:, drink_title:) -> {
      echo "Added new candidate: " <> name
      notify_listeners(model)

      actor.continue(
        Model(
          ..model,
          state: State(
            ..state,
            candidates: dict.insert(
              state.candidates,
              uuid.v4(),
              Candidate(name:, drink_title:),
            ),
          ),
        ),
      )
    }

    SetState(state) -> {
      notify_listeners(model)
      actor.continue(Model(..model, state:))
    }
    GetState(ret) -> {
      process.send(ret, model.state)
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
        state: State(messages: [], candidates: dict.new()),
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
