import gleam/dict
import gleam/set
import gleam/erlang/process
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision
import voter

pub type Model {
  // #(name, value)
  Model(
    messages: List(#(String, String)),
    voters: dict.Dict(process.Pid ,process.Subject(voter.Message)),
  )
}

pub type Message {
  NoOp
  NewMessage(#(String, String))
  RegisterVoter(process.Pid, process.Subject(voter.Message))
  DeregisterVoter(process.Pid)
}

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
  case message {
    NoOp -> actor.continue(model)
    NewMessage(message) -> {
      actor.continue(Model(..model, messages: [message, ..model.messages]))
    }
    RegisterVoter(pid, voter) ->
      actor.continue(Model(..model, voters: dict.insert(model.voters, pid, voter)))
    DeregisterVoter(pid) ->
      actor.continue(Model(..model, voters: dict.delete(model.voters, pid)))
  }
}

pub fn start(name: process.Name(Message)) {
  actor.new(Model(messages: [], voters: dict.new()))
  |> actor.named(name)
  |> actor.on_message(handler)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() { start(name) })
}
