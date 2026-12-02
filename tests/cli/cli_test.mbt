///|
async test "foreground CLI reports state, restarts a service and shuts down" {
  let suffix = if @env.get_env_var("SystemRoot") is Some(_) {
    ".exe"
  } else {
    ""
  }
  let cli = "./_build/native/debug/build/cmd/moondev/moondev" + suffix
  @async.with_timeout(12000, () => {
    @async.with_task_group(group => {
      let (stdin, input) = @process.write_to_process()
      defer input.close()
      let (output, stdout) = @process.read_from_process()
      defer output.close()
      let child = @process.spawn(
        group,
        cli,
        ["up", "--config", "examples/multi-service/moondev.json"],
        stdin~,
        stdout~,
        no_wait=true,
      )
      guard output.read_until("\n") is Some(banner) &&
        banner.contains("Foreground session") else {
        fail("foreground supervisor did not start")
      }
      for ;; {
        input.write("status --json\n")
        guard output.read_until("\n") is Some(line) else {
          fail("missing status response")
        }
        let state = @json.parse(line)
        if state is [{ "phase": "Healthy", .. }, { "phase": "Healthy", .. }] {
          break
        }
        @async.sleep(50)
      }
      input.write("logs --service api\n")
      guard output.read_until("\n") is Some(logs) &&
        logs.contains("api listening") else {
        fail("missing service logs")
      }
      input.write("restart web\n")
      guard output.read_until("\n") is Some(confirmation) &&
        confirmation.contains("Restart requested") else {
        fail("restart control failed")
      }
      for ;; {
        input.write("status --json\n")
        guard output.read_until("\n") is Some(line) else {
          fail("missing status response")
        }
        if @json.parse(line) is [_, { "phase": "Healthy", "starts": 2, .. }] {
          break
        }
        @async.sleep(50)
      }
      input.write("down\n")
      guard output.read_until("\n") is Some(final_state) &&
        @json.parse(final_state)
        is [{ "phase": "Stopped", .. }, { "phase": "Stopped", .. }] else {
        fail("shutdown did not report both services stopped")
      }
      assert_eq(child.wait(), 0)
      for port in [19171, 19172] {
        let still_listening = @socket.Tcp::connect_to_host("127.0.0.1", port~) catch {
          _ => continue
        }
        still_listening.close()
        fail("demo service still listening after shutdown")
      }
    })
  })
}
