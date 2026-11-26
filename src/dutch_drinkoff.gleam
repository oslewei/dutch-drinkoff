import admin_socket
import gleam/bytes_tree
import gleam/erlang/application
import gleam/erlang/process.{type Subject}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/io
import gleam/json
import gleam/option.{None, Some}
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor
import gleam/string
import logging
import lustre.{type Runtime}
import lustre/attribute
import lustre/element
import lustre/element/html
import lustre/server_component
import mist.{type Connection, type ResponseData}
import state/state
import user/admin
import user/viewer
import user/voter
import viewer_socket
import voter_socket

type Page {
  Voter
  Admin
  Viewer
}

fn serve_html(page: Page) -> Response(ResponseData) {
  let is_voter = case page {
    Voter -> True
    _ -> False
  }

  let script =
    "
    const component = document.querySelector('#server-component');

    component.addEventListener('lustre:mount', () => {
      const name = localStorage.getItem('voter-name');

      if (name === null) return;

      const target = component.shadowRoot.querySelector('#voter-event-target');

      target.dispatchEvent(
        new CustomEvent('voter-name', {
          detail: name,
        })
      );
    });

    component.addEventListener('save-voter-name', (event) => {
    console.log(\"saved voter name\")
      localStorage.setItem('voter-name', event.detail);
    });

    component.addEventListener('clear-voter-name', () => {
      localStorage.removeItem('voter-name');
    });
    "
  let draggable_script = case is_voter {
    True ->
      html.script(
        [attribute.type_("module"), attribute.src("/draggable.js")],
        "",
      )
    False -> element.none()
  }

  let html =
    html.html([], [
      html.head([], [
        html.meta([attribute.charset("utf-8")]),
        html.meta([
          attribute.name("viewport"),
          attribute.content("width=device-width, initial-scale=1"),
        ]),
        html.link([attribute.rel("stylesheet"), attribute.href("/main.css")]),
        html.title([], "Dutch Drinkoff"),
        html.script(
          [attribute.type_("module"), attribute.src("/lustre/runtime.mjs")],
          "",
        ),
      ]),
      html.body([], [
        server_component.element(
          [
            attribute.id("server-component"),
            server_component.route(case page {
              Voter -> "/ws"
              Admin -> "/admin/ws"
              Viewer -> "/viewer/ws"
            }),
          ],
          [],
        ),
        html.script([], case is_voter {
          True -> script
          False -> ""
        }),
        draggable_script,
      ]),
    ])
    |> element.to_document_string_tree
    |> bytes_tree.from_string_tree

  response.new(200)
  |> response.set_body(mist.Bytes(html))
  |> response.set_header("content-type", "text/html")
  |> response.set_header("cache-control", "no-store")
}

fn serve_runtime() -> Response(ResponseData) {
  serve_file(
    "lustre",
    "/static/lustre-server-component.mjs",
    "application/javascript",
  )
}

fn serve_file(
  priv_directory: String,
  file: String,
  content_type: String,
) -> Response(ResponseData) {
  let assert Ok(priv) = application.priv_directory(priv_directory)
  let file_path = priv <> file

  case mist.send_file(file_path, offset: 0, limit: None) {
    Ok(file) -> {
      response.new(200)
      |> response.set_header("content-type", content_type)
      |> response.set_header("cache-control", "no-store")
      |> response.set_body(file)
    }
    Error(error) -> {
      logging.log(
        logging.Error,
        "Failed to serve file \""
          <> file_path
          <> "\": "
          <> string.inspect(error),
      )
      not_found()
    }
  }
}

fn not_found() -> Response(ResponseData) {
  response.new(404)
  |> response.set_body(mist.Bytes(bytes_tree.new()))
}

fn handler(
  request: Request(Connection),
  voter_factory_name: voter.SupervisorName,
  admin_factory_name: admin.SupervisorName,
  viewer_factory_name: viewer.SupervisorName,
  state_name: process.Name(state.Message),
) -> Response(ResponseData) {
  logging.log(
    logging.Debug,
    "Request " <> string.inspect(request.method) <> " " <> request.path,
  )

  case request.path_segments(request) {
    [] -> serve_html(Voter)
    ["lustre", "runtime.mjs"] -> serve_runtime()
    ["ws"] -> voter_socket.serve_voter(request, voter_factory_name, state_name)
    ["main.css"] -> serve_file("dutch_drinkoff", "/main.css", "text/css")
    ["draggable.js"] ->
      serve_file("dutch_drinkoff", "/draggable.js", "application/javascript")
    ["viewer"] -> serve_html(Viewer)
    ["viewer", "ws"] ->
      viewer_socket.serve_viewer(request, viewer_factory_name, state_name)
    ["admin", ..rest] ->
      case rest {
        [] -> serve_html(Admin)
        ["ws"] ->
          admin_socket.serve_admin(request, admin_factory_name, state_name)
        _ -> {
          logging.log(logging.Warning, "Unknown admin route: " <> request.path)
          not_found()
        }
      }
    _ -> {
      logging.log(logging.Warning, "Unknown route: " <> request.path)
      not_found()
    }
  }
}

pub fn main() -> Nil {
  logging.configure()
  logging.set_level(logging.Info)

  logging.log(logging.Info, "Starting Dutch Drinkoff")

  let voter_factory_name: voter.SupervisorName =
    process.new_name("voter_factory")
  let admin_factory_name: admin.SupervisorName =
    process.new_name("admin_factory")
  let viewer_factory_name: viewer.SupervisorName =
    process.new_name("viewer_factory")
  let state_name: process.Name(state.Message) = process.new_name("state")

  let assert Ok(_main_supervisor) =
    static_supervisor.new(static_supervisor.OneForOne)
    |> static_supervisor.add(state.supervised(state_name, state.storage_path))
    |> static_supervisor.add(voter.factory_supervised(voter_factory_name))
    |> static_supervisor.add(admin.factory_supervised(admin_factory_name))
    |> static_supervisor.add(viewer.factory_supervised(viewer_factory_name))
    |> static_supervisor.start

  logging.log(
    logging.Info,
    "State, voter, admin and viewer supervisors started",
  )

  let assert Ok(_) =
    mist.new(handler(
      _,
      voter_factory_name,
      admin_factory_name,
      viewer_factory_name,
      state_name,
    ))
    |> mist.bind("localhost")
    |> mist.start

  logging.log(logging.Info, "Listening on http://localhost:4000")

  process.sleep_forever()
}
