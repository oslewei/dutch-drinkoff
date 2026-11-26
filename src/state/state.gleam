import state/protocol
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision
import gleam/set

pub type Model {
  // #(name, value)
  Model(
    state: State,
    listeners: dict.Dict(process.Pid, process.Subject(protocol.StateChanged)),
  )
}

pub type State {
  State (
    messages: List(#(String, String))
  )
}

pub type Message {
  NoOp
  NewMessage(#(String, String))
  RegisterListener(process.Pid, process.Subject(protocol.StateChanged))
  DeregsiterListener(process.Pid)
  QueryState(process.Subject(State))
}

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
  case message {
    NoOp -> actor.continue(model)
    NewMessage(message) -> {
      actor.continue(Model(..model, state: State([message, ..model.state.messages])))
    }
    RegisterListener(pid, voter) -> {
      let _monitor = process.monitor(pid)

      actor.continue(
        Model(..model, listeners: dict.insert(model.listeners, pid, voter)),
      )
    }
    DeregsiterListener(pid) ->
      actor.continue(Model(..model, listeners: dict.delete(model.listeners, pid)))
    QueryState(ret) -> {
      process.send(ret, model.state)
      actor.continue(model)
    }
  }
}

pub fn start(name: process.Name(Message)) {
  actor.new_with_initialiser(1000, fn(subj) {
    let selector = process.new_selector()
    |> process.select_monitors(fn (down) {
      let assert process.ProcessDown(pid:, ..) = down
      DeregsiterListener(pid)
    })

    Ok(actor.initialised(
      Model(state: State([]), listeners: dict.new())
    )
    |> actor.selecting(selector)
    |> actor.returning(subj)
    )
  })
  |> actor.named(name)
  |> actor.on_message(handler)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() { start(name) })
}
