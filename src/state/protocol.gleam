import gleam/erlang/process

pub type Registration(a) {
  Register(process.Pid, process.Subject(a))
  Deregister(process.Pid)
}
