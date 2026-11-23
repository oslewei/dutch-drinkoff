import gleam/erlang/process
import gleam/otp/actor
import gleam/otp/supervision

pub type Model = Int

pub type Message {
  NoOp
}

pub fn start(name: process.Name(Message)) {
  actor.new(0)
  |> actor.named(name)
  |> actor.start
}

pub fn supervised(name: process.Name(Message)) {
  supervision.worker(fn() {start(name)})
}
