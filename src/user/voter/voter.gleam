import user/voter/message
import gleam/erlang/process
import gleam/list
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import lustre
import lustre/attribute
import lustre/effect
import lustre/element
import lustre/element/html
import lustre/event
import state/state

pub type Model {
  LogIn(current_name: String)
  Voting(
    name: String,
    current_message: String,
    messages: List(#(String, String)),
  )
}

pub fn component() -> lustre.App(StartArguments, Model, message.Message) {
  lustre.application(init, update, view)
}

pub type SupervisorName =
  process.Name(
    factory_supervisor.Message(
      StartArguments,
      process.Subject(lustre.RuntimeMessage(message.Message)),
    ),
  )

pub fn factory_supervised(
  name: process.Name(
    factory_supervisor.Message(
      StartArguments,
      process.Subject(lustre.RuntimeMessage(message.Message)),
    ),
  ),
) -> supervision.ChildSpecification(
  factory_supervisor.Supervisor(
    StartArguments,
    process.Subject(lustre.RuntimeMessage(message.Message)),
  ),
) {
  lustre.factory(component())
  |> factory_supervisor.named(name)
  |> factory_supervisor.supervised
}

fn view(model: Model) -> element.Element(message.Message) {
  case model {
    LogIn(current_name) ->
      html.div([], [
        html.input([
          attribute.type_("text"),
          attribute.value(current_name),
          event.on_input(message.UserInputtedName),
        ]),
        html.button(
          [
            event.on_click(message.UserSubmittedName),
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
          event.on_input(message.VoterInputtedMessage),
        ]),
      ])
  }
}

fn update(model: Model, msg: message.Message) -> #(Model, effect.Effect(message.Message)) {
  #(
    case model, msg {
      LogIn(..), message.UserInputtedName(name) -> LogIn(name)
      LogIn(current_name:), message.UserSubmittedName -> {
        Voting(name: current_name, current_message: "", messages: [])
      }
      Voting(..), message.VoterInputtedMessage(message) ->
        Voting(..model, current_message: message)
      Voting(..), message.VoterSentMessage -> todo
      _, message.NoOp -> model
      _, _ -> {
        echo model
        echo msg
        panic as "Invalid combination"
      }
    },
    effect.none(),
  )
}

pub type StartArguments {
  StartArguments(state_name: process.Name(state.Message))
}

fn init(start_arguments: StartArguments) -> #(Model, effect.Effect(message.Message)) {
  echo "Started new voter"
  #(LogIn(""), effect.none())
}
