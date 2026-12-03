///|
fn record(
  bytes : Array[Byte],
  oversized : Bool,
  service : @config.Service,
  stream : String,
  history : @logging.Buffer,
  epoch : Int64,
) -> Unit {
  let text = if oversized {
    "[oversized output omitted]"
  } else {
    let message = @utf8.decode_lossy(Bytes::from_array(bytes))
      .trim_end(chars="\r")
      .to_owned()
    // Omit the entire line to avoid partial replacement and disclosure.
    if service.env
      .iter()
      .any(pair => {
        pair.1
        .split("\n")
        .any(fragment => {
          let fragment = fragment.trim_end(chars="\r")
          fragment.length() > 0 && message.contains(fragment)
        })
      }) {
      "[output containing configured environment value omitted]"
    } else {
      message
    }
  }
  history.append({
    service: service.name,
    stream,
    elapsed_ms: @async.now() - epoch,
    text,
  })
}

///|
async fn collect(
  input : @process.ReadFromProcess,
  service : @config.Service,
  stream : String,
  history : @logging.Buffer,
  epoch : Int64,
) -> Unit {
  defer input.close()
  let line = []
  let mut oversized = false
  while input.read_some(max_len=4096) is Some(chunk) {
    for byte in chunk {
      if byte == b'\n' {
        record(line, oversized, service, stream, history, epoch)
        line.clear()
        oversized = false
      } else if line.length() == 4096 {
        oversized = true
      } else {
        line.push(byte)
      }
    }
  }
  if line.length() > 0 || oversized {
    record(line, oversized, service, stream, history, epoch)
  }
}

///|
#derive(Debug)
suberror LaunchError {
  LaunchError(String)
}

///|
pub async fn spawn(
  group : @async.TaskGroup[Unit],
  service : @config.Service,
  history : @logging.Buffer,
  epoch : Int64,
  linux_launcher? : String,
) -> (@process.Process, async () -> Unit) {
  guard service.command is [program, .. arguments] && program.length() > 0 else {
    raise LaunchError("empty executable")
  }
  let (stdout, stdout_target) = @process.read_from_process()
  errdefer stdout.close()
  errdefer stdout_target.close()
  let (stderr, stderr_target) = @process.read_from_process()
  errdefer stderr.close()
  errdefer stderr_target.close()
  let cwd = service.cwd.map(path => path[:])
  let child_env = Map::from_iter(service.env.iter())
  // The Windows runtime needs a Windows directory and a nonempty environment block.
  if @env.get_env_var("SystemRoot") is Some(root) &&
    !child_env.iter().any(pair => pair.0.to_lower() == "systemroot") {
    child_env["SystemRoot"] = root
  }
  let marker = if linux_launcher is Some(_) {
    let directory = @fs.tmpdir(prefix="moondevstack-reaper")
    let path = directory + "/started"
    group.add_defer(() => {
      @fs.remove(path) catch {
        _ => ()
      }
      @fs.rmdir(directory, recursive=false) catch {
        _ => ()
      }
    })
    Some(path)
  } else {
    None
  }
  let (program, arguments) = match (linux_launcher, marker) {
    (Some(helper), Some(path)) =>
      (
        helper,
        [
          "--internal-linux-reaper",
          path,
          @env.get_env_var("PATH").unwrap_or("/bin:/usr/bin"),
          ..service.command,
        ][:],
      )
    _ => (program, arguments)
  }
  let (input, writer) = @process.write_to_process()
  group.add_defer(() => writer.close())
  let cancel_handler = if marker is Some(_) {
    @process.CancellationHandler(_ => writer.close())
  } else {
    @process.graceful_cancel(timeout=1500)
  }
  let child = @process.spawn(
    group,
    program,
    arguments,
    cwd?,
    extra_env=child_env,
    inherit_env=false,
    stdin=input,
    stdout=stdout_target,
    stderr=stderr_target,
    cancel_handler~,
    no_wait=true,
  )
  if marker is None {
    writer.close()
  }
  let out = group.spawn(no_wait=true, allow_failure=true, () => {
    collect(stdout, service, "stdout", history, epoch)
  })
  let err = group.spawn(no_wait=true, allow_failure=true, () => {
    collect(stderr, service, "stderr", history, epoch)
  })
  if marker is Some(path) {
    @async.with_timeout(service.startup_ms, () => {
      while child.try_wait() is None && !@fs.exists(path) {
        @async.sleep(10)
      }
    })
  }
  (
    child,
    () => {
      ignore(
        @async.with_timeout_opt(300, () => {
          out.wait() catch {
            _ => ()
          }
          err.wait() catch {
            _ => ()
          }
        }),
      )
    },
  )
}
