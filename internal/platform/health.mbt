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
    let passed = @async.with_timeout_opt(remaining.to_int().min(500), () => {
      probe(service.health) catch {
        _ => false
      }
    })
    if passed == Some(true) {
      return child.try_wait() is None
    }
    if @async.now() < deadline {
      @async.sleep(50)
    }
  }
}
