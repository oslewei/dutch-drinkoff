import admin
import state
import gleam/otp/static_supervisor
import gleam/bytes_tree
import gleam/erlang/application
import gleam/erlang/process.{type Subject}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/io
import gleam/json
import gleam/option.{None, Some}
import gleam/otp/factory_supervisor
import lustre.{type Runtime}
import lustre/attribute
import lustre/element
import lustre/element/html
import lustre/server_component
import mist.{type Connection, type ResponseData}
import voter

fn serve_html(admin: Bool) -> Response(ResponseData) {
  let html =
    html.html([], [
      html.head([], [
        html.meta([attribute.charset("utf-8")]),
        html.meta([
          attribute.name("viewport"),
          attribute.content("width=device-width, initial-scale=1"),
        ]),
        html.title([], "Dutch Drinkoff"),
        html.script(
          [attribute.type_("module"), attribute.src("/lustre/runtime.mjs")],
          "",
        ),
      ]),
      html.body([], [
        server_component.element([server_component.route(case admin {True -> "/admin" False -> ""} <> "/ws")], []),
      ]),
    ])
    |> element.to_document_string_tree
    |> bytes_tree.from_string_tree

  response.new(200)
  |> response.set_body(mist.Bytes(html))
  |> response.set_header("content-type", "text/html")
}

fn serve_runtime() -> Response(ResponseData) {
  let assert Ok(priv) = application.priv_directory("lustre")
  let file_path = priv <> "/static/lustre-server-component.mjs"

  case mist.send_file(file_path, offset: 0, limit: None) {
    Ok(file) -> {
      response.new(200)
      |> response.set_header("content-type", "application/javascript")
      |> response.set_body(file)
    }
    Error(error) -> {
      echo error
      response.new(500)
      |> response.set_body(mist.Bytes(bytes_tree.new()))
    }
  }
}

type SupervisorName(a) = process.Name(factory_supervisor.Message(Nil, Subject(lustre.RuntimeMessage(a))))

type Socket(a) {
  Socket(
    component: process.Subject(lustre.RuntimeMessage(a)),
    self: Subject(server_component.ClientMessage(a)),
  )
}

fn socket_init(runtime_name: SupervisorName(a)) -> #(Socket(a), option.Option(process.Selector(server_component.ClientMessage(a)))) {
  let assert Ok(component) = factory_supervisor.get_by_name(runtime_name)
  |> factory_supervisor.start_child(Nil)

  let self = process.new_subject()
  let selector =
    process.new_selector()
    |> process.select(self)

  server_component.register_subject(self)
  |> process.send(component.data, _)

  #(Socket(component: component.data, self:), Some(selector))
}

fn socket_handler(
  state: Socket(a),
  message: mist.WebsocketMessage(server_component.ClientMessage(a)),
  connection: mist.WebsocketConnection,
) {
  case message {
    mist.Text(json) -> {
      case json.parse(json, server_component.runtime_message_decoder()) {
        Ok(runtime_message) -> process.send(state.component, runtime_message)
        Error(_) -> Nil
      }

      mist.continue(state)
    }
    mist.Binary(_) -> mist.continue(state)
    mist.Custom(client_message) -> {
      let json = server_component.client_message_to_json(client_message)
      let assert Ok(_) = mist.send_text_frame(connection, json.to_string(json))

      mist.continue(state)
    }
    mist.Closed | mist.Shutdown -> mist.stop()
  }
}

fn socket_close(state: Socket(a)) {
  lustre.shutdown()
  |> process.send(state.component, _)
}

fn serve_voter(request: Request(Connection), voter_factory_name: SupervisorName(voter.Message)) -> Response(ResponseData) {
  mist.websocket(
    request:,
    on_init: fn(_) {socket_init(voter_factory_name)},
    handler: socket_handler,
    on_close: socket_close,
  )
}

fn serve_admin(request: Request(Connection), admin_factory_name: SupervisorName(admin.Message)) {
  mist.websocket(
    request:,
    on_init: fn(_) {socket_init(admin_factory_name)},
    handler: socket_handler,
    on_close: socket_close,
  )
}

fn not_found() -> Response(ResponseData) {
  response.new(404)
  |> response.set_body(mist.Bytes(bytes_tree.new()))
}

fn handler(request: Request(Connection), voter_factory_name: SupervisorName(voter.Message), admin_factory_name: SupervisorName(admin.Message)) -> Response(ResponseData) {
  case request.path_segments(request) {
    [] -> serve_html(False)
    ["lustre", "runtime.mjs"] -> serve_runtime()
    ["ws"] -> serve_voter(request, voter_factory_name)
    ["admin", ..rest] ->
      case rest {
        [] -> serve_html(True)
        ["ws"] -> serve_admin(request, admin_factory_name)
        _ -> not_found()
      }
    _ -> {
      echo request
      not_found()
    }
  }
}


pub fn main() -> Nil {
  let voter_factory_name: SupervisorName(voter.Message) = process.new_name("voter_factory")
  let admin_factory_name: SupervisorName(admin.Message) = process.new_name("voter_factory")
  let state_name = process.new_name("state")

  let assert Ok(_main_supervisor) = static_supervisor.new(static_supervisor.OneForOne)
  |> static_supervisor.add(state.supervised(state_name))
  |> static_supervisor.add(voter.factory_supervised(voter_factory_name))
  |> static_supervisor.add(admin.factory_supervised(admin_factory_name))
  |> static_supervisor.start

  let assert Ok(_) =
    mist.new(handler(_, voter_factory_name, admin_factory_name))
    |> mist.bind("localhost")
    |> mist.start

  process.sleep_forever()
}
