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
  UserStartedRound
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
    past_rounds: List(state.Round),
    round_started: Bool,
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

fn candidate_list(
  candidates: List(state.Candidate),
) -> element.Element(Message) {
  case candidates {
    [] -> html.p([attribute.class("empty")], [html.text("No candidates yet.")])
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
}

fn message_list(messages: List(#(String, String))) -> element.Element(Message) {
  case messages {
    [] -> html.p([attribute.class("empty")], [html.text("No messages yet.")])
    _ ->
      html.div([attribute.class("message-list")], {
        use #(author, text) <- list.map(messages)
        html.div([attribute.class("message")], [
          html.span([attribute.class("message-author")], [
            html.text(author <> ":"),
          ]),
          html.span([attribute.class("message-text")], [html.text(text)]),
        ])
      })
  }
}

fn past_round_view(
  round: state.Round,
  number: Int,
) -> element.Element(Message) {
  let status = case round.started {
    True -> ""
    False -> " (not started)"
  }

  let meta =
    int.to_string(dict.size(round.candidates))
    <> " candidate(s), "
    <> int.to_string(list.length(round.messages))
    <> " message(s), "
    <> int.to_string(dict.size(round.votes))
    <> " vote(s)"
    <> status

  html.section([attribute.class("past-round")], [
    html.h3([], [html.text("Round " <> int.to_string(number))]),
    html.p([attribute.class("round-meta")], [html.text(meta)]),
    html.h4([], [html.text("Candidates")]),
    candidate_list(dict.values(round.candidates)),
    html.h4([], [html.text("Messages")]),
    message_list(round.messages),
  ])
}

fn past_rounds_view(rounds: List(state.Round)) -> element.Element(Message) {
  case rounds {
    [] -> html.p([attribute.class("empty")], [html.text("No past rounds yet.")])
    _ ->
      html.div([attribute.class("past-rounds")], {
        // Newest round first, numbered in chronological order.
        use round, index <- list.index_map(rounds)
        past_round_view(round, list.length(rounds) - index)
      })
  }
}

fn view(model: Model) -> element.Element(Message) {
  let Model(state_name: _, page:) = model
  case page {
    LoggedOut(current_password:, current_username:, wrong_password:) ->
      html.div([attribute.class("page")], [
        html.h1([], [html.text("Admin")]),
        html.div([attribute.class("login")], [
          html.input([
            attribute.type_("text"),
            attribute.placeholder("Username"),
            attribute.value(current_username),
            event.on_input(UserTypedUsername),
          ]),
          html.input([
            attribute.type_("password"),
            attribute.placeholder("Password"),
            attribute.value(current_password),
            event.on_input(UserTypedPassword),
          ]),
          case wrong_password {
            True ->
              html.p([attribute.class("error")], [
                html.text("Wrong password"),
              ])
            False -> element.none()
          },
          html.button([event.on_click(UserSubmittedLogin)], [
            html.text("Submit"),
          ]),
          return_to_voter(),
        ]),
      ])
    Dashboard(
      candidate_name:,
      drink_title:,
      candidates:,
      past_rounds:,
      round_started:,
    ) ->
      html.div([attribute.class("page")], [
        html.h1([], [html.text("Welcome Admin")]),
        html.section([attribute.class("candidates")], [
          html.h2([], [html.text("Candidates")]),
          candidate_list(candidates),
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
        html.section([attribute.class("round-status")], [
          html.h2([], [html.text("Round")]),
          html.p([], [
            html.text(case round_started {
              True ->
                "The round is live. Voters can rank the candidates and save their vote."
              False -> "Not started yet. Add candidates, then start the round."
            }),
          ]),
          html.button(
            [
              event.on_click(UserStartedRound),
              attribute.disabled(round_started),
            ],
            [
              html.text(case round_started {
                True -> "Round started"
                False -> "Start round"
              }),
            ],
          ),
        ]),
        html.div([attribute.class("round-form")], [
          html.h2([], [html.text("New round")]),
          html.button([event.on_click(UserSubmittedRound)], [
            html.text("New round"),
          ]),
        ]),
        html.section([attribute.class("rounds")], [
          html.h2([], [html.text("Past rounds")]),
          past_rounds_view(past_rounds),
        ]),
        return_to_voter(),
      ])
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
                past_rounds: [],
                round_started: False,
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
      logging.log(logging.Info, "Admin created a new round")

      process.named_subject(state_name)
      |> process.send(state.AddRound)

      #(
        Model(..model, page: Dashboard(..page, round_started: False)),
        effect.none(),
      )
    }
    Dashboard(..), UserStartedRound -> {
      logging.log(logging.Info, "Admin started the round")

      process.named_subject(state_name)
      |> process.send(state.StartRound)

      #(
        Model(..model, page: Dashboard(..page, round_started: True)),
        effect.none(),
      )
    }
    Dashboard(..), StateChanged -> {
      let full_state =
        process.named_subject(state_name)
        |> process.call_forever(state.GetState)

      let candidates = dict.values(full_state.current_round.candidates)
      let past_rounds = full_state.past_rounds
      let round_started = full_state.current_round.started

      logging.log(
        logging.Debug,
        "Admin dashboard refreshed, "
          <> int.to_string(list.length(candidates))
          <> " candidate(s), "
          <> int.to_string(list.length(past_rounds))
          <> " past round(s)",
      )

      #(
        Model(
          ..model,
          page: Dashboard(..page, candidates:, past_rounds:, round_started:),
        ),
        effect.none(),
      )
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
