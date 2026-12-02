///|
async fn probe(health : @config.Health) -> Bool {
  match health {
    Process => true
    Tcp(host, port) => {
      let socket = @socket.Tcp::connect_to_host(host, port~)
      socket.close()
      true
    }
    Http(url) => {
      let (response, stream) = @http.get_stream(url)
      defer stream.close()
      response.code >= 200 && response.code < 300
    }
  }
}

///|
async fn probe_bounded(health : @config.Health, timeout : Int32) -> Bool {
  @async.with_timeout_opt(timeout, () => probe(health) catch { _ => false }) ==
  Some(true)
}

///|
/// Wait for service readiness, exiting early if the child terminates.
pub async fn ready(child : @process.Process, service : @config.Service) -> Bool {
  let deadline = @async.now() + service.startup_ms.to_int64()
  for ;; {
    if child.try_wait() is Some(_) {
      return false
    }
    let remaining = deadline - @async.now()
    if remaining <= 0L {
      return false
    }
    if probe_bounded(service.health, remaining.to_int().min(500)) {
      return child.try_wait() is None
    }
    if @async.now() < deadline {
      @async.sleep(50)
    }
  }
}

///|
/// Return the child's exit code, or None after three consecutive failed probes.
pub async fn monitor(
  child : @process.Process,
  health : @config.Health,
) -> Int32? {
  if health is Process {
    return Some(child.wait())
  }
  for consecutive = 0 {
    if @async.with_timeout_opt(1000, () => child.wait()) is Some(code) {
      return Some(code)
    }
    let passed = probe_bounded(health, 500)
    if child.try_wait() is Some(code) {
      return Some(code)
    }
    if passed {
      continue 0
    }
    if consecutive == 2 {
      return None
    }
    continue consecutive + 1
  }
}
