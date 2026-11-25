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
    voters: set.Set(process.Subject(voter.Message)),
  )
}

pub type Message {
  NoOp
  NewMessage(#(String, String))
  RegisterVoter(process.Subject(voter.Message))
  DeregisterVoter(process.Subject(voter.Message))
}

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
  case message {
    NoOp -> actor.continue(model)
    NewMessage(message) -> {
      actor.continue(Model(..model, messages: [message, ..model.messages]))
    }
    RegisterVoter(voter) ->
      actor.continue(Model(..model, voters: set.insert(model.voters, voter)))
    DeregisterVoter(voter) ->
      actor.continue(Model(..model, voters: set.delete(model.voters, voter)))
  }
}

pub fn start(name: process.Name(Message)) {
  actor.new(Model(messages: [], voters: set.new()))
  |> actor.named(name)
  |> actor.on_message(handler)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() { start(name) })
}
