import gleam/erlang/process
import gleam/list
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import lustre
import lustre/attribute
import lustre/element
import lustre/element/html
import lustre/event

const correct_username = "admin"

const correct_password = "password"

pub type Message {
  NoOp
  UserSubmittedLogin
  UserTypedUsername(usr: String)
  UserTypedPassword(pass: String)
}

pub type Model {
  LoggedOut(
    current_password: String,
    current_username: String,
    wrong_password: Bool,
  )
  Dashboard
}

pub fn component() {
  lustre.simple(init, update, view)
}

pub type SupervisorName =
  process.Name(
    factory_supervisor.Message(
      Nil,
      process.Subject(lustre.RuntimeMessage(Message)),
    ),
  )

pub fn factory_supervised(
  name: SupervisorName) -> supervision.ChildSpecification(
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
    Dashboard -> html.h1([], [html.text("Welcome Admin")])
    LoggedOut(current_password:, current_username:, wrong_password:) ->
      html.div([], [
        html.input([
          attribute.type_("text"),
          attribute.value(current_username),
          event.on_input(UserTypedUsername),
        ]),
        html.input([
          attribute.type_("password"),
          attribute.value(current_password),
          event.on_input(UserTypedPassword),
        ]),
        html.text(case wrong_password {
          True -> "WRONG PASSWORD"
          False -> ""
        }),
        html.button([event.on_click(UserSubmittedLogin)], [html.text("Submit")]),
      ])
  }
}

fn update(model: Model, msg: Message) -> Model {
  case msg, model {
    UserSubmittedLogin, LoggedOut(current_password:, current_username:, ..) ->
      case
        current_username == correct_username
        && current_password == correct_password
      {
        True -> Dashboard
        False ->
          LoggedOut(
            current_username: "",
            current_password: "",
            wrong_password: True,
          )
      }
    UserTypedPassword(pass), LoggedOut(..) ->
      LoggedOut(..model, current_password: pass)
    UserTypedUsername(user), LoggedOut(..) ->
      LoggedOut(..model, current_username: user)
    _, _ -> {
      echo model
      echo msg
      panic as "invalid combination of event and model"
    }
  }
}

fn init(_) -> Model {
  echo "Started new Admin"
  LoggedOut(wrong_password: False, current_password: "", current_username: "")
}
