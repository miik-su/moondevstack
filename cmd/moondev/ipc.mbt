///|
#cfg(platform="windows")
fn private_ipc_available() -> Bool {
  false
}

///|
#cfg(not(platform="windows"))
fn private_ipc_available() -> Bool {
  true
}

///|
let loopback : UInt32 = 0x7f000001

///|
fn same_token(expected : String, supplied : String) -> Bool {
  guard supplied.length() == expected.length() else { return false }
  let mut delta = 0
  for i in 0..<expected.length() {
    delta = delta.lor(expected[i].to_int().lxor(supplied[i].to_int()))
  }
  delta == 0
}

///|
fn control_mac(key : Bytes, message : String) -> String {
  let mac = @crypto.hmac(@crypto.SHA256::new(), key, @utf8.encode(message))
  @hex.encode(Bytes::from_array(mac))
}

///|
fn control_nonce() -> String raise Usage {
  guard @env.rand(32) is Some(random) else {
    raise Usage("secure random source is unavailable")
  }
  @hex.encode(random)
}

///|
async fn read_frame(input : &@io.Reader, limit : Int32) -> Json {
  let bytes = []
  while input.read_some(max_len=(limit - bytes.length() + 1).min(4096))
        is Some(chunk) {
    for byte in chunk {
      if byte == b'\n' {
        return @json.parse(
          @utf8.decode(Bytes::from_array(bytes)),
          reject_duplicate_keys=true,
        )
      }
      guard bytes.length() < limit else {
        raise Usage("control message is too large")
      }
      bytes.push(byte)
    }
  }
  raise Usage("control message ended before its delimiter")
}

///|
async fn serve_control(
  server : @socket.TcpServer,
  key : Bytes,
  session : @supervisor.Session,
) -> Unit {
  server.run_forever(
    (client, _) => {
      @async.with_timeout(2000, () => {
        guard read_frame(client, 128) is String(challenge) &&
          challenge.length() == 64 else {
          raise Usage("invalid control challenge")
        }
        let nonce = control_nonce()
        let proof : Json = [
          Json::string(nonce),
          Json::string(control_mac(key, "server:" + challenge + ":" + nonce)),
        ]
        client.write(proof.stringify() + "\n")
        let result = match read_frame(client, 1024) {
          [String(supplied), Array(args) as body] if same_token(
              control_mac(
                key,
                "command:" + challenge + ":" + nonce + ":" + body.stringify(),
              ),
              supplied,
            ) &&
            args.length() <= 3 => {
            let words = []
            for value in args {
              guard value is String(word) else {
                raise Usage("invalid control command")
              }
              words.push(word)
            }
            session_command(session, words[:])
          }
          _ => reply(["control authentication failed"], code=1)
        }
        let response : Json = [
          Json::number(result.code.to_double()),
          @json.ToJson::to_json(result.lines),
        ]
        client.write(response.stringify() + "\n")
        if result.stop {
          session.stop()
        }
      })
    },
    allow_failure=true,
    max_connections=8,
  )
}

///|
async fn run_with_instance(
  session : @supervisor.Session,
  directory : String,
) -> Bool {
  guard private_ipc_available() else {
    raise Usage("cross-terminal control requires POSIX file permissions")
  }
  guard @env.rand(32) is Some(secret) else {
    raise Usage("secure random source is unavailable")
  }
  let token = @hex.encode(secret)
  let server = @socket.TcpServer(@socket.Addr::new(loopback, 0))
  defer server.close()
  // Exclusive creation also rejects symlinks and prevents another instance taking this name.
  @fs.mkdir(directory, permission=0o700, allow_exist=false)
  let endpoint = directory + "/endpoint"
  let pending = directory + "/pending"
  defer {
    @fs.remove(pending) catch {
      _ => ()
    }
    @fs.remove(endpoint) catch {
      _ => ()
    }
    @fs.rmdir(directory, recursive=false) catch {
      _ => ()
    }
  }
  let data : Json = [
    Json::number(server.addr.port().to_double()),
    Json::string(token),
  ]
  @fs.write_file(
    pending,
    data.stringify() + "\n",
    create_mode=CreateNew,
    permission=0o600,
  )
  @fs.rename(pending, endpoint)
  output_line("Foreground session started. Enter help for controls.")
  session.run(interact=session => {
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => control(session))
      serve_control(server, secret, session)
    })
  })
}

///|
async fn send_control(directory : String, words : ArrayView[String]) -> Int32 {
  guard private_ipc_available() else {
    raise Usage("cross-terminal control requires POSIX file permissions")
  }
  let endpoint = directory + "/endpoint"
  guard @fs.kind(directory, follow_symlink=false) is Directory &&
    @fs.kind(endpoint, follow_symlink=false) is Regular else {
    raise Usage("instance endpoint is unavailable")
  }
  let file = @fs.open(endpoint, mode=ReadOnly)
  defer file.close()
  guard file.kind() is Regular else {
    raise Usage("instance endpoint is unavailable")
  }
  let descriptor = read_frame(file, 256)
  guard descriptor is [Number(port, ..), String(token)] &&
    port >= 1.0 &&
    port <= 65535.0 &&
    port == port.to_int().to_double() &&
    token.length() == 64 else {
    raise Usage("invalid instance endpoint")
  }
  @async.with_timeout(3000, () => {
    let client = @socket.Tcp::connect(
      @socket.Addr::new(loopback, port.to_int()),
    )
    defer client.close()
    let key = @hex.decode(token)
    let challenge = control_nonce()
    client.write(Json::string(challenge).stringify() + "\n")
    guard read_frame(client, 256) is [String(nonce), String(proof)] &&
      nonce.length() == 64 &&
      same_token(control_mac(key, "server:" + challenge + ":" + nonce), proof) else {
      raise Usage("could not authenticate the running instance")
    }
    let body = @json.ToJson::to_json(words.to_owned())
    let request : Json = [
      Json::string(
        control_mac(
          key,
          "command:" + challenge + ":" + nonce + ":" + body.stringify(),
        ),
      ),
      body,
    ]
    client.write(request.stringify() + "\n")
    // Log rows are escaped once as JSON and again in the reply's output line.
    guard read_frame(client, 2 * 1024 * 1024)
      is [Number(code, ..), Array(lines)] &&
      (code == 0.0 || code == 1.0 || code == 2.0) else {
      raise Usage("invalid control response")
    }
    for item in lines {
      guard item is String(line) else {
        raise Usage("invalid control response")
      }
      if code == 0.0 {
        output_line(line)
      } else {
        @stdio.stderr.write(line + "\n")
      }
    }
    code.to_int()
  })
}

///|
async fn remote_command(args : ArrayView[String]) -> Int32 {
  let mut instance = None
  let words = []
  for rest = args {
    match rest {
      [] => break
      ["--instance", path, .. tail] if instance is None &&
        path.length() > 0 &&
        !path.has_prefix("--") => {
        instance = Some(path)
        continue tail
      }
      ["--instance", ..] => raise Usage("expected one --instance DIRECTORY")
      [word, .. tail] => {
        words.push(word)
        continue tail
      }
    }
  }
  guard instance is Some(directory) else {
    raise Usage("expected --instance DIRECTORY")
  }
  match words {
    ["down"]
    | ["status"]
    | ["status", "--json"]
    | ["logs"]
    | ["logs", "--service", _]
    | ["restart", _] => send_control(directory, words[:])
    _ => raise Usage("invalid session control arguments")
  }
}
