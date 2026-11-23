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

fn serve_html() -> Response(ResponseData) {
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
        server_component.element([server_component.route("ws")], []),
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

type Socket {
  Socket(
    component: process.Subject(lustre.RuntimeMessage(voter.Message)),
    self: Subject(server_component.ClientMessage(voter.Message)),
  )
}

fn socket_init(runtime_name: SupervisorName) -> #(Socket, option.Option(process.Selector(server_component.ClientMessage(voter.Message)))) {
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
  state: Socket,
  message: mist.WebsocketMessage(server_component.ClientMessage(voter.Message)),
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

fn socket_close(state: Socket) {
  lustre.shutdown()
  |> process.send(state.component, _)
}

fn serve_app(request: Request(Connection), runtime_name: SupervisorName) -> Response(ResponseData) {
  mist.websocket(
    request:,
    on_init: fn(_) {socket_init(runtime_name)},
    handler: socket_handler,
    on_close: socket_close,
  )
}

fn not_found() -> Response(ResponseData) {
  response.new(404)
  |> response.set_body(mist.Bytes(bytes_tree.new()))
}

fn handler(request: Request(Connection), runtime_name: SupervisorName) -> Response(ResponseData) {
  case request.path_segments(request) {
    [] -> serve_html()
    ["lustre", "runtime.mjs"] -> serve_runtime()
    ["ws"] -> serve_app(request, runtime_name)
    ["admin", ..rest] ->
      case rest {
        [] -> todo
        ["ws"] -> todo
        _ -> not_found()
      }
    _ -> {
      echo request
      not_found()
    }
  }
}

type SupervisorName = process.Name(factory_supervisor.Message(Nil, Subject(lustre.RuntimeMessage(voter.Message))))

pub fn main() -> Nil {
  let voter_factory_name: SupervisorName = process.new_name("voter_factory")
  let state_name = process.new_name("state")

  let assert Ok(_main_supervisor) = static_supervisor.new(static_supervisor.OneForOne)
  |> static_supervisor.add(state.supervised(state_name))
  |> static_supervisor.add(voter.factory(voter_factory_name))
  |> static_supervisor.start

  let assert Ok(_) =
    mist.new(handler(_, voter_factory_name))
    |> mist.bind("localhost")
    |> mist.start

  process.sleep_forever()
}
