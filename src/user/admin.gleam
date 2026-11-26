import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import gleam/string
import logging
import lustre
import lustre/attribute
import lustre/effect
import lustre/element
import lustre/element/html
import lustre/event
import lustre/server_component
import state/state

const correct_username = "admin"

const correct_password = "password"

pub type Message {
  NoOp
  StateChanged
  UserSubmittedLogin
  UserTypedUsername(usr: String)
  UserTypedPassword(pass: String)

  UserTypedCandidateName(name: String)
  UserTypedDrinkTitle(title: String)
  UserSubmittedCandidate

  UserSubmittedRound
}

pub type Page {
  LoggedOut(
    current_password: String,
    current_username: String,
    wrong_password: Bool,
  )
  Dashboard(
    candidate_name: String,
    drink_title: String,
    candidates: List(state.Candidate),
  )
}

pub type Model {
  Model(state_name: process.Name(state.Message), page: Page)
}

pub fn component() -> lustre.App(StartArguments, Model, Message) {
  lustre.application(init, update, view)
}

pub type StartArguments {
  StartArguments(state_name: process.Name(state.Message))
}

pub type SupervisorName =
  process.Name(
    factory_supervisor.Message(
      StartArguments,
      process.Subject(lustre.RuntimeMessage(Message)),
    ),
  )

pub fn factory_supervised(
  name: SupervisorName,
) -> supervision.ChildSpecification(
  factory_supervisor.Supervisor(
    StartArguments,
    process.Subject(lustre.RuntimeMessage(Message)),
  ),
) {
  lustre.factory(component())
  |> factory_supervisor.named(name)
  |> factory_supervisor.supervised
}

fn return_to_voter() -> element.Element(Message) {
  html.a([attribute.href("/"), attribute.class("return-link")], [
    html.text("Back to voter page"),
  ])
}

fn view(model: Model) -> element.Element(Message) {
  let Model(state_name: _, page:) = model
  case page {
    LoggedOut(current_password:, current_username:, wrong_password:) ->
      html.div([attribute.class("login")], [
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
        return_to_voter(),
      ])
    Dashboard(candidate_name:, drink_title:, candidates:) -> {
      let candidates_view = case candidates {
        [] ->
          html.p([attribute.class("empty")], [
            html.text("No candidates yet."),
          ])
        _ ->
          html.div([attribute.class("candidate-list")], {
            use state.Candidate(name:, drink_title:) <- list.map(candidates)
            html.div([attribute.class("candidate")], [
              html.span([attribute.class("candidate-name")], [html.text(name)]),
              html.span([attribute.class("candidate-drink")], [
                html.text(drink_title),
              ]),
            ])
          })
      }

      html.div([attribute.class("admin-dashboard")], [
        html.h1([], [html.text("Welcome Admin")]),
        html.section([attribute.class("candidates")], [
          html.h2([], [html.text("Candidates")]),
          candidates_view,
        ]),
        html.div([attribute.class("candidate-form")], [
          html.h2([], [html.text("Add candidate")]),
          html.input([
            attribute.type_("text"),
            attribute.placeholder("Candidate name"),
            attribute.value(candidate_name),
            event.on_input(UserTypedCandidateName),
          ]),
          html.input([
            attribute.type_("text"),
            attribute.placeholder("Drink title"),
            attribute.value(drink_title),
            event.on_input(UserTypedDrinkTitle),
          ]),
          html.button([event.on_click(UserSubmittedCandidate)], [
            html.text("Add candidate"),
          ]),
        ]),
        html.div([attribute.class("round-form")], [
          html.h2([], [html.text("Add round")]),
          html.button([event.on_click(UserSubmittedRound)], [
            html.text("Add round"),
          ]),
        ]),
        return_to_voter(),
      ])
    }
  }
}

fn update(model: Model, msg: Message) -> #(Model, effect.Effect(Message)) {
  let Model(state_name:, page:) = model
  case page, msg {
    LoggedOut(..), UserTypedPassword(pass) -> #(
      Model(..model, page: LoggedOut(..page, current_password: pass)),
      effect.none(),
    )
    LoggedOut(..), UserTypedUsername(user) -> #(
      Model(..model, page: LoggedOut(..page, current_username: user)),
      effect.none(),
    )
    LoggedOut(current_password:, current_username:, ..), UserSubmittedLogin ->
      case
        current_username == correct_username
        && current_password == correct_password
      {
        True -> {
          logging.log(logging.Info, "Admin logged in")

          let state_subject = process.named_subject(state_name)

          #(
            Model(
              ..model,
              page: Dashboard(
                candidate_name: "",
                drink_title: "",
                candidates: [],
              ),
            ),
            effect.batch([
              server_component.select(fn(_dispatch, subject) {
                process.send(
                  state_subject,
                  state.RegisterListener(process.self(), subject),
                )

                process.new_selector()
                |> process.select_map(subject, fn(_msg) { StateChanged })
              }),
              effect.from(fn(dispatch) {
                // this so the state gets updated in one centralized place
                dispatch(StateChanged)
              }),
            ]),
          )
        }
        False -> {
          logging.log(
            logging.Warning,
            "Admin login failed for username: " <> current_username,
          )

          #(
            Model(
              ..model,
              page: LoggedOut(
                current_username: "",
                current_password: "",
                wrong_password: True,
              ),
            ),
            effect.none(),
          )
        }
      }
    Dashboard(..), UserTypedCandidateName(name) -> #(
      Model(..model, page: Dashboard(..page, candidate_name: name)),
      effect.none(),
    )
    Dashboard(..), UserTypedDrinkTitle(title) -> #(
      Model(..model, page: Dashboard(..page, drink_title: title)),
      effect.none(),
    )
    Dashboard(..), UserSubmittedCandidate ->
      case string.trim(page.candidate_name), string.trim(page.drink_title) {
        "", _ | _, "" -> #(model, effect.none())
        name, title -> {
          logging.log(
            logging.Info,
            "Admin added candidate \""
              <> name
              <> "\" with drink \""
              <> title
              <> "\"",
          )

          process.named_subject(state_name)
          |> process.send(state.AddCandidate(name, title))

          #(
            Model(
              ..model,
              page: Dashboard(..page, candidate_name: "", drink_title: ""),
            ),
            effect.none(),
          )
        }
      }
    Dashboard(..), UserSubmittedRound -> {
      logging.log(logging.Info, "Admin started a new round")

      process.named_subject(state_name)
      |> process.send(state.AddRound)

      #(model, effect.none())
    }
    Dashboard(..), StateChanged -> {
      let current_round =
        process.named_subject(state_name)
        |> process.call_forever(state.GetCurrentround)

      let candidates = dict.values(current_round.candidates)

      logging.log(
        logging.Debug,
        "Admin dashboard refreshed, "
          <> int.to_string(list.length(candidates))
          <> " candidate(s)",
      )

      #(Model(..model, page: Dashboard(..page, candidates:)), effect.none())
    }
    _, _ -> {
      logging.log(logging.Error, "Invalid admin event: " <> string.inspect(msg))
      panic as "invalid combination of event and model"
    }
  }
}

fn init(start_arguments: StartArguments) -> #(Model, effect.Effect(Message)) {
  logging.log(logging.Info, "Started new Admin component")
  #(
    Model(
      state_name: start_arguments.state_name,
      page: LoggedOut(
        wrong_password: False,
        current_password: "",
        current_username: "",
      ),
    ),
    effect.none(),
  )
}
