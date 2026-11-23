import gleam/erlang/process
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import lustre/element/html
import lustre/element
import lustre

pub type Message {
  NoOp
}

pub type Model {
  Model
}

pub fn component() -> lustre.App(Nil, Model, Message) {
  lustre.simple(init, update, view)
}

pub fn factory(name: process.Name(factory_supervisor.Message(Nil, process.Subject(lustre.RuntimeMessage(Message))))) -> supervision.ChildSpecification(factory_supervisor.Supervisor(Nil, process.Subject(lustre.RuntimeMessage(Message)))) {
  lustre.factory(component())
  |> factory_supervisor.named(name)
  |> factory_supervisor.supervised
}

fn view(_model: Model) -> element.Element(a) {
  html.div([], [
    html.h1([

    ], [html.text("Hello world")])
  ])
}

fn update(model: Model, msg: Message) -> Model {
  case msg {
    NoOp -> model
  }
}

fn init(_: Nil) -> Model {
  echo "Started new voter"
  Model
}
