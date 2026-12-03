///|
struct ControlResult {
  lines : Array[String]
  code : Int32
  stop : Bool
}

///|
fn reply(
  lines : Array[String],
  code~ : Int32 = 0,
  stop~ : Bool = false,
) -> ControlResult {
  { lines, code, stop, }
}

///|
fn session_command(
  session : @supervisor.Session,
  words : ArrayView[String],
) -> ControlResult {
  match words {
    ["down"] => reply([], stop=true)
    ["restart", name] =>
      if session.restart(name) {
        reply(["Restart requested for \{name}"])
      } else {
        reply(["Service is not ready or does not exist"], code=1)
      }
    ["status", "--json"] =>
      reply([@json.ToJson::to_json(session.status()).stringify()])
    ["status"] =>
      reply(
        [
          for service in session.status() => {
            "\{service.name}\t\{@json.ToJson::to_json(service.phase).stringify()}\t\{service.reason.unwrap_or("")}"
          }
        ],
      )
    ["logs"] | ["logs", "--service", _] => {
      let recent : Json = {
        "dropped": session.dropped_logs(),
        "entries": @json.ToJson::to_json(session.logs(words.get(2), 50)),
      }
      reply([recent.stringify()])
    }
    [] => reply([])
    _ =>
      reply(
        ["Controls: status [--json], logs [--service NAME], restart NAME, down"],
        code=2,
      )
  }
}

///|
async fn control(session : @supervisor.Session) -> Unit {
  let line = []
  let mut oversized = false
  while @stdio.stdin.read_some(max_len=256) is Some(chunk) {
    for byte in chunk {
      if byte == b'\n' {
        if !oversized {
          let words = @utf8.decode_lossy(Bytes::from_array(line))
            .trim()
            .split(" ")
            .filter(word => word.length() != 0)
            .map(word => word.to_owned())
            .collect()
          let result = session_command(session, words[:])
          for line in result.lines {
            output_line(line)
          }
          if result.stop {
            session.stop()
            return
          }
        }
        line.clear()
        oversized = false
      } else if line.length() == 256 {
        oversized = true
      } else {
        line.push(byte)
      }
    }
  }
}
