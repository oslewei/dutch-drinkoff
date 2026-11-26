import gleam/erlang/process
import gleam/http/request
import gleam/http/response
import gleam/json
import gleam/option.{Some}
import gleam/otp/factory_supervisor
import gleam/string
import logging
import lustre
import lustre/server_component
import mist
import state/state
import user/admin

type SupervisorName =
  process.Name(
    factory_supervisor.Message(
      admin.StartArguments,
      process.Subject(lustre.RuntimeMessage(admin.Message)),
    ),
  )

type VoterSocket {
  Socket(
    component: process.Subject(lustre.RuntimeMessage(admin.Message)),
    self: process.Subject(server_component.ClientMessage(admin.Message)),
  )
}

fn socket_init(
  runtime_name: SupervisorName,
  state_name: process.Name(state.Message),
) -> #(
  VoterSocket,
  option.Option(process.Selector(server_component.ClientMessage(admin.Message))),
) {
  let assert Ok(component) =
    factory_supervisor.get_by_name(runtime_name)
    |> factory_supervisor.start_child(admin.StartArguments(state_name))

  logging.log(logging.Info, "Admin websocket opened")

  let self = process.new_subject()
  let selector =
    process.new_selector()
    |> process.select(self)

  server_component.register_subject(self)
  |> process.send(component.data, _)

  #(Socket(component: component.data, self:), Some(selector))
}

fn socket_handler(
  state: VoterSocket,
  message: mist.WebsocketMessage(server_component.ClientMessage(a)),
  connection: mist.WebsocketConnection,
) {
  case message {
    mist.Text(json) -> {
      case json.parse(json, server_component.runtime_message_decoder()) {
        Ok(runtime_message) -> process.send(state.component, runtime_message)
        Error(error) -> {
          logging.log(
            logging.Warning,
            "Invalid admin websocket message: " <> string.inspect(error),
          )
          Nil
        }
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

fn socket_close(state: VoterSocket) {
  logging.log(logging.Info, "Admin websocket closed")

  lustre.shutdown()
  |> process.send(state.component, _)
}

pub fn serve_admin(
  request: request.Request(mist.Connection),
  admin_factory_name: SupervisorName,
  state_name: process.Name(state.Message),
) -> response.Response(mist.ResponseData) {
  mist.websocket(
    request:,
    on_init: fn(_) { socket_init(admin_factory_name, state_name) },
    handler: socket_handler,
    on_close: socket_close,
  )
}
