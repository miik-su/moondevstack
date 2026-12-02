///|
fn long_command() -> Array[String] {
  match @env.get_env_var("SystemRoot") {
    Some(root) => [root + "\\System32\\PING.EXE", "-t", "127.0.0.1"]
    None => ["/bin/sleep", "30"]
  }
}

///|
fn service(
  name : String,
  command : Array[String],
  dependencies~ : Array[String] = [],
  health~ : @config.Health = Process,
  restart~ : @config.Restart = Never,
) -> @config.Service {
  {
    name,
    command,
    cwd: None,
    dependencies,
    env: Map([]),
    health,
    restart,
    startup_ms: 150,
  }
}

///|
async test "launch failures exhaust retries and block dependents" {
  let session = @supervisor.Session::new({
    services: [
      service("db", ["./moondevstack-missing-executable"], restart=OnFailure(2)),
      service("app", long_command(), dependencies=["db"]),
    ],
    parallelism: 2,
  })
  assert_false(@async.with_timeout(5000, () => session.run()))
  let statuses = session.status()
  assert_eq(statuses[0].phase, @lifecycle.Failed)
  assert_eq(statuses[0].retries, 2)
  assert_eq(statuses[1].phase, @lifecycle.Blocked)
}

///|
async test "manual restart and shutdown complete with running children" {
  let session = @supervisor.Session::new({
    services: [
      service("db", long_command()),
      service("app", long_command(), dependencies=["db"]),
    ],
    parallelism: 1,
  })
  assert_true(
    @async.with_timeout(10000, () => {
      session.run(interact=session => {
        while !session.status().iter().all(s => s.phase is Healthy) {
          @async.sleep(25)
        }
        assert_true(session.restart("app"))
        while session.status()[1].starts < 2 ||
              !(session.status()[1].phase is Healthy) {
          @async.sleep(5)
        }
        session.stop()
      })
    }),
  )
  for item in session.status() {
    assert_eq(item.phase, @lifecycle.Stopped)
  }
}
