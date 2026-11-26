import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order.{Eq}
import gleam/otp/factory_supervisor
import gleam/otp/supervision
import gleam/result
import gleam/string
import logging
import lustre
import lustre/attribute
import lustre/effect
import lustre/element
import lustre/element/html
import lustre/server_component
import ranking
import state/state
import youid/uuid

pub type Message {
  StateChanged
}

pub type Model {
  Model(state_name: process.Name(state.Message), round: Option(state.Round))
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

pub fn component() -> lustre.App(StartArguments, Model, Message) {
  lustre.application(init, update, view)
}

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

fn init(start_arguments: StartArguments) -> #(Model, effect.Effect(Message)) {
  logging.log(logging.Info, "Started new viewer component")

  let state_subject = process.named_subject(start_arguments.state_name)

  #(
    Model(state_name: start_arguments.state_name, round: None),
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
        // Load the current round straight away.
        dispatch(StateChanged)
      }),
    ]),
  )
}

fn update(model: Model, msg: Message) -> #(Model, effect.Effect(Message)) {
  case msg {
    StateChanged -> {
      let round =
        process.named_subject(model.state_name)
        |> process.call_forever(state.GetCurrentRound)

      #(Model(..model, round: Some(round)), effect.none())
    }
  }
}

pub type ScoreRow {
  ScoreRow(id: uuid.Uuid, candidate: state.Candidate, points: Int)
}

fn score_rows(round: state.Round) -> List(ScoreRow) {
  let totals = ranking.totals(round)

  round.candidates
  |> dict.to_list
  |> list.map(fn(entry) {
    let #(id, candidate) = entry
    let points = dict.get(totals, id) |> result.unwrap(0)
    ScoreRow(id:, candidate:, points:)
  })
  |> list.sort(fn(a, b) {
    case int.compare(b.points, a.points) {
      Eq -> string.compare(a.candidate.name, b.candidate.name)
      order -> order
    }
  })
}

fn bar_height(points: Int, max_points: Int) -> Int {
  case max_points, points {
    0, _ -> 0
    _, 0 -> 0
    max, _ -> int.max(points * 100 / max, 2)
  }
}

fn bar_chart(rows: List(ScoreRow)) -> element.Element(Message) {
  let max_points = list.fold(rows, 0, fn(max, row) { int.max(max, row.points) })

  html.div([attribute.class("bar-chart")], {
    use row <- list.map(rows)

    html.div([attribute.class("bar-column")], [
      html.span([attribute.class("bar-score")], [
        html.text(int.to_string(row.points)),
      ]),
      html.div([attribute.class("bar-area")], [
        html.div(
          [
            attribute.class("bar-fill"),
            attribute.style(
              "height",
              int.to_string(bar_height(row.points, max_points)) <> "%",
            ),
          ],
          [],
        ),
      ]),
      html.div([attribute.class("bar-label")], [
        html.span([attribute.class("candidate-name")], [
          html.text(row.candidate.name),
        ]),
        html.span([attribute.class("candidate-drink")], [
          html.text(row.candidate.drink_title),
        ]),
      ]),
    ])
  })
}

fn round_view(round: state.Round) -> element.Element(Message) {
  let status = case round.started {
    True -> "Round in progress"
    False -> "Waiting for the admin to start the round"
  }

  let meta =
    status <> " · " <> int.to_string(dict.size(round.votes)) <> " vote(s)"

  let chart = case score_rows(round) {
    [] -> html.p([attribute.class("empty")], [html.text("No candidates yet.")])
    rows -> bar_chart(rows)
  }

  html.div([attribute.class("viewer-round")], [
    html.p([attribute.class("round-meta")], [html.text(meta)]),
    chart,
  ])
}

fn view(model: Model) -> element.Element(Message) {
  let content = case model.round {
    None -> html.p([attribute.class("empty")], [html.text("Connecting…")])
    Some(round) -> round_view(round)
  }

  html.div([attribute.class("viewer")], [
    html.h1([], [html.text("Dutch Drinkoff")]),
    content,
  ])
}
