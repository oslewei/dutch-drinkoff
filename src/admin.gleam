import lustre
import lustre/element
import lustre/element/html

pub type Message {
  NoOp
}

pub type Model {
  Model
}

pub fn component() {
  lustre.simple(init, update, view)
}

fn view(model: Model) -> element.Element(a) {
  html.div([], [html.h1([], [html.text("Hello admin")])])
}

fn update(model: Model, msg: Message) -> Model {
  case msg {
    NoOp -> model
  }
}

fn init(_) -> Model {
  Model
}
