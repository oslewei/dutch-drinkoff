import lustre/effect
import gleam/erlang/process
import gleam/list
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import lustre
import lustre/attribute
import lustre/element
import lustre/element/html
import lustre/event

pub type Message {
  NoOp
  UserInputtedName(name: String)
  UserSubmittedName
  VoterInputtedMessage(message: String)
  VoterSentMessage
  SystemReceivedMessage(message: #(String, String))
}

pub type Model {
  LogIn(current_name: String)
  Voting(
    name: String,
    current_message: String,
    messages: List(#(String, String)),
  )
}

pub fn component() -> lustre.App(Nil, Model, Message) {
  lustre.application(init, update, view)
}

pub fn factory_supervised(
  name: process.Name(
    factory_supervisor.Message(
      Nil,
      process.Subject(lustre.RuntimeMessage(Message)),
    ),
  ),
) -> supervision.ChildSpecification(
  factory_supervisor.Supervisor(
    Nil,
    process.Subject(lustre.RuntimeMessage(Message)),
  ),
) {
  lustre.factory(component())
  |> factory_supervisor.named(name)
  |> factory_supervisor.supervised
}

fn view(model: Model) -> element.Element(Message) {
  case model {
    LogIn(current_name) ->
      html.div([], [
        html.input([
          attribute.type_("text"),
          attribute.value(current_name),
          event.on_input(UserInputtedName),
        ]),
        html.button(
          [
            event.on_click(UserSubmittedName),
          ],
          [html.text("Submit")],
        ),
      ])
    Voting(name:, current_message:, messages:) ->
      html.div([], [
        html.h1([], [html.text("Hello " <> name <> "!")]),
        html.div([], {
          use #(name, msg) <- list.map(messages)
          html.text(name <> ": " <> msg)
        }),
        html.input([
          attribute.type_("text"),
          attribute.value(current_message),
          event.on_input(VoterInputtedMessage),
        ]),
      ])
  }
}

fn update(model: Model, msg: Message) -> #(Model, effect.Effect(Message)) {
  #(case model, msg {
    LogIn(..), UserInputtedName(name) -> LogIn(name)
    LogIn(current_name:), UserSubmittedName ->
      Voting(name: current_name, current_message: "", messages: [])
    Voting(..), VoterInputtedMessage(message) ->
      Voting(..model, current_message: message)
    _, NoOp -> model
    _, _ -> {
      echo model
      echo msg
      panic as "Invalid combination"
    }
  }, effect.none())
}

fn init(_: Nil) -> #(Model, effect.Effect(Message)) {
  echo "Started new voter"
  #(LogIn(""), effect.none())
}
