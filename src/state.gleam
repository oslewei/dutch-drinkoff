import gleam/erlang/process
import gleam/otp/actor
import gleam/otp/supervision

pub type Model = Int

pub type Message {
  NoOp
}

fn handler(model: Model, message: Message) -> actor.Next(Model, Message) {
  case message {
    NoOp -> actor.continue(model)
  }
}

pub fn start(name: process.Name(Message)) {
  actor.new(0)
  |> actor.named(name)
  |> actor.on_message(handler)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() {start(name)})
}
