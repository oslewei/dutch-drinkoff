
pub type Message {
  NoOp
  UserInputtedName(name: String)
  UserSubmittedName
  VoterInputtedMessage(message: String)
  VoterSentMessage
  SystemReceivedMessage(message: #(String, String))
}
