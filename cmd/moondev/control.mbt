///|
async fn control_line(session : @supervisor.Session, line : String) -> Bool {
  let words = line
    .split(" ")
    .filter(word => word.length() != 0)
    .map(word => word.to_owned())
    .collect()
  match words {
    ["down"] => {
      session.stop()
      false
    }
    ["restart", name] => {
      if session.restart(name) {
        output_line("Restart requested for \{name}")
      } else {
        output_line("Service is not ready or does not exist")
      }
      true
    }
    ["status", "--json"] => {
      output_line(@json.ToJson::to_json(session.status()).stringify())
      true
    }
    ["status"] => {
      for service in session.status() {
        output_line(
          "\{service.name}\t\{@json.ToJson::to_json(service.phase).stringify()}\t\{service.reason.unwrap_or("")}",
        )
      }
      true
    }
    ["logs"] | ["logs", "--service", _] => {
      let service = words.get(2)
      let recent : Json = {
        "dropped": session.dropped_logs(),
        "entries": @json.ToJson::to_json(session.logs(service, 50)),
      }
      output_line(recent.stringify())
      true
    }
    [] => true
    _ => {
      output_line(
        "Controls: status [--json], logs [--service NAME], restart NAME, down",
      )
      true
    }
  }
}

///|
async fn control(session : @supervisor.Session) -> Unit {
  let line = []
  let mut oversized = false
  while @stdio.stdin.read_some(max_len=256) is Some(chunk) {
    for byte in chunk {
      if byte == b'\n' {
        if !oversized &&
          !control_line(
            session,
            @utf8.decode_lossy(Bytes::from_array(line)).trim().to_owned(),
          ) {
          return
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
