///|
/// Readiness condition checked before dependents can start.
#derive(Debug, Eq)
pub(all) enum Health {
  Process
  Tcp(String, Int32)
  Http(String)
}

///|
/// A bounded number of retries after the initial attempt.
#derive(Debug, Eq)
pub(all) enum Restart {
  Never
  OnFailure(Int32)
}

///|
#derive(Debug)
pub(all) struct Service {
  name : String
  command : Array[String]
  cwd : String?
  dependencies : Array[String]
  env : Map[String, String]
  health : Health
  restart : Restart
  startup_ms : Int32
}

///|
#derive(Debug)
pub(all) struct Stack {
  services : Array[Service]
  parallelism : Int32
}

///|
#derive(Debug)
pub suberror InvalidConfig {
  InvalidConfig(String, String)
}

///|
pub impl Show for InvalidConfig with fn output(self, logger) {
  let InvalidConfig(path, message) = self
  logger.write_string("\{path}: \{message}")
}
