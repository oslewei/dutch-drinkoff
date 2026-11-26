import gleam/erlang/application
import gleeunit
import logging
import simplifile

pub fn main() -> Nil {
  gleeunit.main()
}

// gleeunit test functions end in `_test`
pub fn hello_world_test() {
  let assert Ok(priv) = application.priv_directory("dutch_drinkoff")
  let file_path = priv <> "/main.css"
  logging.log(logging.Debug, "Checking stylesheet at " <> file_path)
  let assert Ok(True) = simplifile.exists(file_path, False)
}
