///|
async test "HTTP gates dependency startup and sustained health loss stops the upstream" {
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let port = server.addr.port()
  let accepting = Ref(false)
  let db = {
    ..service(
      "db",
      long_command(),
      health=Http("http://127.0.0.1:\{port}/health"),
    ),
    startup_ms: 3000,
  }
  let session = @supervisor.Session::new({
    services: [
      db,
      service(
        "app",
        long_command(),
        dependencies=["db"],
        health=Tcp("127.0.0.1", port),
      ),
    ],
    parallelism: 2,
  })
  @async.with_timeout(15000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        server.run_forever(
          (_req, _body, conn) => {
            if accepting.val {
              conn.send_response(200, "OK")
            } else {
              conn.send_response(503, "Unavailable")
            }
            conn.end_response()
          },
          allow_failure=true,
        )
      })
      assert_false(
        session.run(interact=session => {
          while !(session.status()[0].phase is Running) {
            @async.sleep(10)
          }
          @async.sleep(150)
          assert_eq(session.status()[1].starts, 0)
          accepting.val = true
          while !(session.status()[1].phase is Healthy) {
            @async.sleep(10)
          }
          accepting.val = false
          while !(session.status()[0].phase is Failed) {
            @async.sleep(25)
          }
          assert_eq(
            session.status()[0].reason,
            Some("service failed three consecutive health checks"),
          )
          session.stop()
        }),
      )
    })
  })
}

///|
async test "readiness timeout stops child and blocks dependent" {
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let url = "http://\{server.addr.to_string()}/never-ready"
  // A listening socket that never responds to HTTP exercises the probe deadline.
  let session = @supervisor.Session::new({
    services: [
      service("db", long_command(), health=Http(url)),
      service("app", long_command(), dependencies=["db"]),
    ],
    parallelism: 2,
  })
  assert_false(@async.with_timeout(6000, () => session.run()))
  assert_eq(session.status()[0].reason, Some("readiness check timed out"))
  assert_eq(session.status()[1].phase, @lifecycle.Blocked)
}
