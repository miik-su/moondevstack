///|
async test "a stale endpoint cannot trick the client into sending a command" {
  guard @fs.exists("/proc/self/fd") else { return }
  let cli = "./_build/native/debug/build/cmd/moondev/moondev.exe"
  let directory = @fs.tmpdir(prefix="moondevstack-stale")
  defer @fs.rmdir(directory, recursive=true)
  let listener = @socket.TcpServer(@socket.Addr::new(0x7f000001, 0))
  defer listener.close()
  let token = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  let descriptor : Json = [
    Json::number(listener.addr.port().to_double()),
    Json::string(token),
  ]
  @fs.write_file(
    directory + "/endpoint",
    descriptor.stringify() + "\n",
    permission=0o600,
  )
  @async.with_timeout(6000, () => {
    @async.with_task_group(group => {
      let client = group.spawn(() => {
        @process.collect_stderr(cli, ["down", "--instance", directory])
      })
      let (peer, _) = listener.accept()
      defer peer.close()
      guard peer.read_until("\n") is Some(challenge) &&
        !challenge.contains(token) else {
        fail("client did not send a fresh challenge")
      }
      let invalid_proof : Json = [Json::string(token), Json::string("invalid")]
      peer.write(invalid_proof.stringify() + "\n")
      assert_true(peer.read_some(max_len=1024) is None)
      let (code, error) = client.wait()
      assert_eq(code, 2)
      assert_true(error.text().contains("could not authenticate"))
    })
  })
}

///|
async test "separate clients authenticate and control a private instance" {
  guard @fs.exists("/proc/self/fd") else { return }
  let cli = "./_build/native/debug/build/cmd/moondev/moondev.exe"
  let tmp = @fs.tmpdir(prefix="moondevstack-ipc")
  defer @fs.rmdir(tmp, recursive=true)
  let config = tmp + "/stack.json"
  let instance = tmp + "/instance"
  @fs.write_file(
    config,
    (
      #|{"services":{"worker":{"command":["/bin/sleep","30"]}}}
    ),
  )
  @async.with_timeout(12000, () => {
    @async.with_task_group(group => {
      let (stdin, input) = @process.write_to_process()
      defer input.close()
      let (output, stdout) = @process.read_from_process()
      defer output.close()
      let child = @process.spawn(
        group,
        cli,
        ["up", "--config", config, "--instance", instance],
        stdin~,
        stdout~,
        no_wait=true,
      )
      guard output.read_until("\n") is Some(banner) &&
        banner.contains("Foreground session") else {
        fail("instance did not start")
      }
      let (mode_code, modes) = @process.collect_stdout("stat", [
        "-c",
        "%a",
        instance,
        instance + "/endpoint",
      ])
      assert_eq(mode_code, 0)
      assert_eq(modes.text().trim().to_owned(), "700\n600")
      let duplicate = @process.run(cli, [
        "up", "--config", config, "--instance", instance,
      ])
      assert_true(duplicate != 0)

      let endpoint = @json.parse(@fs.read_file(instance + "/endpoint").text())
      guard endpoint is [Number(port, ..), String(_)] else {
        fail("missing private endpoint")
      }
      let raw = @socket.Tcp::connect(
        @socket.Addr::new(0x7f000001, port.to_int()),
      )
      defer raw.close()
      raw.write(
        Json::string(
          "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
        ).stringify() +
        "\n",
      )
      guard raw.read_until("\n") is Some(_) else {
        fail("missing server proof")
      }
      raw.write("[\"incorrect\",[\"down\"]]\n")
      guard raw.read_until("\n") is Some(rejected) &&
        @json.parse(rejected) is [1, ..] else {
        fail("unauthenticated down was not rejected")
      }

      async fn wait_for_starts(expected : Int32) -> Unit {
        for ;; {
          let (code, response) = @process.collect_stdout(cli, [
            "status", "--instance", instance, "--json",
          ])
          assert_eq(code, 0)
          if @json.parse(response.text())
            is [{ "phase": "Healthy", "starts": Number(starts, ..), .. }] &&
            starts.to_int() == expected {
            break
          }
          @async.sleep(25)
        }
      }
      wait_for_starts(1)
      assert_eq(
        @process.run(cli, ["restart", "worker", "--instance", instance]),
        0,
      )
      wait_for_starts(2)
      let (log_code, log_output) = @process.collect_stdout(cli, [
        "logs", "--instance", instance, "--service", "worker",
      ])
      assert_eq(log_code, 0)
      assert_true(@json.parse(log_output.text()) is { "entries": [], .. })
      assert_eq(@process.run(cli, ["down", "--instance", instance]), 0)
      guard output.read_until("\n") is Some(state) &&
        @json.parse(state) is [{ "phase": "Stopped", .. }] else {
        fail("foreground instance did not complete shutdown")
      }
      assert_eq(child.wait(), 0)
      assert_false(@fs.exists(instance))
    })
  })
}
