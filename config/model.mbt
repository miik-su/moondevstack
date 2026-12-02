///|
/// Readiness condition checked before dependents can start.
pub(all) enum Health {
  Process
  Tcp(String, Int)
  Http(String)
} derive(Debug, Eq)

///|
/// A bounded number of retries after the initial attempt.
pub(all) enum Restart {
  Never
  OnFailure(Int)
} derive(Debug, Eq)

///|
pub(all) struct Service {
  name : String
  command : Array[String]
  cwd : String?
  dependencies : Array[String]
  env : Map[String, String]
  health : Health
  restart : Restart
  startup_ms : Int
} derive(Debug)

///|
pub(all) struct Stack {
  services : Array[Service]
  parallelism : Int
} derive(Debug)

///|
pub suberror InvalidConfig {
  InvalidConfig(String, String)
} derive(Debug)

///|
pub impl Show for InvalidConfig with output(self, logger) {
  let InvalidConfig(path, message) = self
  logger.write_string("\{path}: \{message}")
}
