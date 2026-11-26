import gleam/dynamic
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/json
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
import lustre/element/keyed
import lustre/event
import lustre/server_component
import ranking
import state/protocol
import state/state
import youid/uuid

pub type Message {
  NoOp
  LogOut
  StateChanged
  PageFoundName(name: String)
  UserInputtedName(name: String)
  UserSubmittedName
  VoterInputtedMessage(message: String)
  VoterSentMessage
  CandidatesReordered(ids: List(String))
  UserSubmittedVote
}

pub type Page {
  LogIn(current_name: String)
  Voting(
    name: String,
    current_message: String,
    messages: List(#(String, String)),
    candidates: List(#(uuid.Uuid, state.Candidate)),
    vote_saved: Bool,
    round_started: Bool,
  )
}

pub type Model {
  Model(state_name: process.Name(state.Message), page: Page)
}

pub fn component() -> lustre.App(StartArguments, Model, Message) {
  lustre.application(init, update, view)
}

pub type SupervisorName =
  process.Name(
    factory_supervisor.Message(
      StartArguments,
      process.Subject(lustre.RuntimeMessage(Message)),
    ),
  )

pub fn factory_supervised(
  name: process.Name(
    factory_supervisor.Message(
      StartArguments,
      process.Subject(lustre.RuntimeMessage(Message)),
    ),
  ),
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

fn decode_name() {
  use name <- decode.field("detail", decode.string)
  decode.success(PageFoundName(name))
}

fn decode_candidate_order() -> decode.Decoder(Message) {
  use ids <- decode.field("detail", decode.list(decode.string))
  decode.success(CandidatesReordered(ids))
}

fn waiting_view() -> element.Element(Message) {
  html.section([attribute.class("waiting")], [
    html.h2([], [html.text("Round not started")]),
    html.p([], [
      html.text(
        "Waiting for the admin to start the round. Candidates and voting will appear here.",
      ),
    ]),
  ])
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

fn voting_section(
  current_message: String,
  messages: List(#(String, String)),
  candidates: List(#(uuid.Uuid, state.Candidate)),
  vote_saved: Bool,
) -> element.Element(Message) {
  html.div([], [
    html.section([attribute.class("ranking")], [
      html.h2([], [html.text("Rank the drinks")]),
      html.p([attribute.class("hint")], [
        html.text("Drag rows to rank them. On touch, drag the ≡ handle."),
      ]),
      case candidates {
        [] ->
          html.p([attribute.class("empty")], [html.text("No candidates yet.")])
        _ ->
          html.div([], [
            keyed.ol(
              [
                attribute.id("ranked-candidates"),
                attribute.class("ranked-candidates"),
                server_component.include(
                  event.on("candidate-order", decode_candidate_order()),
                  ["detail"],
                ),
              ],
              list.map(candidates, fn(entry) {
                let #(id, candidate) = entry
                let id = uuid.to_string(id)
                #(
                  id,
                  html.li(
                    [
                      attribute.class("ranked-candidate"),
                      attribute.data("candidate-id", id),
                    ],
                    [
                      html.span(
                        [
                          attribute.class("drag-handle"),
                          attribute.aria_label("Drag to reorder"),
                        ],
                        [html.text("≡")],
                      ),
                      html.span([attribute.class("candidate-name")], [
                        html.text(candidate.name),
                      ]),
                      html.span([attribute.class("candidate-drink")], [
                        html.text(candidate.drink_title),
                      ]),
                    ],
                  ),
                )
              }),
            ),
            html.div([attribute.class("vote-actions")], [
              html.button([event.on_click(UserSubmittedVote)], [
                html.text(case vote_saved {
                  True -> "Update ranking"
                  False -> "Save ranking"
                }),
              ]),
              html.span([attribute.class("vote-saved")], [
                html.text(case vote_saved {
                  True -> "Ranking saved"
                  False -> ""
                }),
              ]),
            ]),
          ])
      },
    ]),
    message_list(messages),
    html.div([attribute.class("message-form")], [
      html.input([
        attribute.type_("text"),
        attribute.placeholder("Type a message"),
        attribute.autocapitalize("sentences"),
        attribute.autocomplete("off"),
        attribute.enterkeyhint("send"),
        attribute.value(current_message),
        event.on_input(VoterInputtedMessage),
        event.on_keydown(fn(key) {
          case key {
            "Enter" -> VoterSentMessage
            _ -> NoOp
          }
        }),
      ]),
      html.button([event.on_click(VoterSentMessage)], [html.text("Submit")]),
    ]),
  ])
}

fn view(model: Model) -> element.Element(Message) {
  let Model(state_name: _, page:) = model
  case page {
    LogIn(current_name) ->
      html.div(
        [
          server_component.include(event.on("voter-name", decode_name()), [
            "detail",
          ]),
          attribute.id("voter-event-target"),
          attribute.class("page"),
        ],
        [
          html.h1([], [html.text("Dutch Drinkoff")]),
          html.div([attribute.class("login")], [
            html.input([
              attribute.type_("text"),
              attribute.placeholder("Your name"),
              attribute.autocapitalize("words"),
              attribute.autocomplete("name"),
              attribute.enterkeyhint("done"),
              attribute.value(current_name),
              event.on_input(UserInputtedName),
              event.on_keydown(fn(key) {
                case key {
                  "Enter" -> UserSubmittedName
                  _ -> NoOp
                }
              }),
            ]),
            html.button(
              [
                event.on_click(UserSubmittedName),
              ],
              [html.text("Submit")],
            ),
          ]),
        ],
      )
    Voting(
      name:,
      current_message:,
      messages:,
      candidates:,
      vote_saved:,
      round_started:,
    ) -> {
      let page_content = case round_started {
        True ->
          voting_section(current_message, messages, candidates, vote_saved)
        False -> waiting_view()
      }

      html.div([attribute.class("page")], [
        html.div([attribute.class("page-header")], [
          html.h1([], [html.text("Hello " <> name <> "!")]),
          html.button([event.on_click(LogOut)], [html.text("Logout")]),
        ]),
        page_content,
      ])
    }
  }
}

fn update(model: Model, msg: Message) -> #(Model, effect.Effect(Message)) {
  let Model(state_name:, page:) = model
  case page, msg {
    LogIn(..), UserInputtedName(name) -> #(
      Model(..model, page: LogIn(name)),
      effect.none(),
    )
    Voting(..), LogOut -> {
      logging.log(logging.Info, "Voter logged out")

      #(
        Model(..model, page: LogIn("")),
        server_component.emit("clear-voter-name", json.string("")),
      )
    }
    // submitted the name
    LogIn(current_name:), UserSubmittedName
    | LogIn(..), PageFoundName(name: current_name)
    -> {
      logging.log(logging.Info, "Voter logged in as " <> current_name)

      let state_subject = process.named_subject(state_name)

      #(
        Model(
          ..model,
          page: Voting(
            name: current_name,
            current_message: "",
            messages: [],
            candidates: [],
            vote_saved: False,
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
          // sends it twice but not a big deal
          server_component.emit("save-voter-name", json.string(current_name)),
        ]),
      )
    }

    Voting(..), VoterInputtedMessage(message) -> {
      #(
        Model(..model, page: Voting(..page, current_message: message)),
        effect.none(),
      )
    }
    Voting(..), VoterSentMessage -> {
      logging.log(logging.Info, "Voter \"" <> page.name <> "\" sent a message")

      process.named_subject(state_name)
      |> process.send(state.AddMessage(#(page.name, page.current_message)))

      #(model, effect.none())
    }
    Voting(candidates: current, ..), CandidatesReordered(ids) -> {
      let candidates = ranking.apply_order(current, ids)

      logging.log(
        logging.Debug,
        "Voter reordered "
          <> int.to_string(list.length(candidates))
          <> " candidate(s)",
      )

      #(
        Model(..model, page: Voting(..page, candidates:, vote_saved: False)),
        effect.none(),
      )
    }
    Voting(name:, candidates:, ..), UserSubmittedVote -> {
      let ranking =
        list.map(candidates, fn(entry) {
          let #(id, _) = entry
          id
        })

      logging.log(
        logging.Info,
        "Voter \""
          <> name
          <> "\" saved a ranking of "
          <> int.to_string(list.length(ranking))
          <> " candidate(s)",
      )

      process.named_subject(state_name)
      |> process.send(state.CastVote(name, ranking))

      #(Model(..model, page: Voting(..page, vote_saved: True)), effect.none())
    }
    // the messages only get updated when the messages is added, this is slow shoul be something less O(n)
    Voting(candidates: previous, vote_saved: previous_vote, ..), StateChanged -> {
      // just wait forever
      // TODO: make this timeout somehow
      let current_round =
        process.named_subject(state_name)
        |> process.call_forever(state.GetCurrentRound)

      let messages = current_round.messages
      let candidates = ranking.merge(previous, current_round.candidates)
      let vote_saved =
        previous_vote && list.length(candidates) == list.length(previous)

      logging.log(
        logging.Debug,
        "Voter view refreshed, "
          <> int.to_string(list.length(messages))
          <> " message(s) and "
          <> int.to_string(list.length(candidates))
          <> " candidate(s)",
      )

      #(
        Model(
          ..model,
          page: Voting(
            ..page,
            messages:,
            candidates:,
            vote_saved:,
            round_started: current_round.started,
          ),
        ),
        effect.none(),
      )
    }
    // Ignore key events that are not Enter (see the name/message inputs).
    _, NoOp -> #(model, effect.none())
    // I dont like tha tthis is a runtime error but whatever
    _, _ -> {
      logging.log(logging.Error, "Invalid voter event: " <> string.inspect(msg))
      panic as "Invalid combination"
    }
  }
}

pub type StartArguments {
  StartArguments(state_name: process.Name(state.Message))
}

fn init(start_arguments: StartArguments) -> #(Model, effect.Effect(Message)) {
  logging.log(logging.Info, "Started new voter component")
  #(
    Model(state_name: start_arguments.state_name, page: LogIn("")),
    effect.none(),
  )
}
