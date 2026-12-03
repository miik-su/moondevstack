///|
let cli = "./_build/native/debug/build/cmd/moondev/moondev.exe"

///|
async fn fixture_config(directory : String, tail : String) -> String {
  let path = directory + "/stack.json"
  // setsid --fork makes the command a grandchild in a different session.
  // It ignores TERM so cleanup must actually reap a forced exit.
  let shell =
    #|/usr/bin/setsid --fork /bin/sh -c 'trap "" TERM; echo "$$" > "$1.tmp"; /bin/mv -f "$1.tmp" "$1"; exec /bin/sleep 300' moondev "$1"
    #|while [ ! -s "$1" ]; do /bin/sleep 0.01; done
  let command = @json.ToJson::to_json([
    "/bin/sh",
    "-c",
    shell + "\n" + tail,
    "moondev",
    directory + "/detached",
  ])
  let value : Json = { "services": { "worker": { "command": command } } }
  @fs.write_file(path, value.stringify())
  path
}

///|
async fn detached_pid(directory : String) -> String {
  let path = directory + "/detached"
  while !@fs.exists(path) || @fs.file_size(path) == 0L {
    @async.sleep(15)
  }
  let pid = @fs.read_file(path).text().trim().to_owned()
  assert_true(pid.length() > 0 && pid.iter().all(c => c is ('0'..<='9')))
  pid
}

///|
async test "down reaps a detached grandchild without touching an unrelated process" {
  guard @fs.exists("/proc/thread-self/children") else { return }
  let directory = @fs.tmpdir(prefix="moondevstack-descendants")
  defer @fs.rmdir(directory, recursive=true)
  let config = fixture_config(directory, "exec /bin/sleep 300")
  @async.with_timeout(12000, () => {
    @async.with_task_group(group => {
      let unrelated = @process.spawn(group, "/bin/sleep", ["300"], no_wait=true)
      let (input, writer) = @process.write_to_process()
      defer writer.close()
      let (reader, output) = @process.read_from_process()
      defer reader.close()
      let app = @process.spawn(
        group,
        cli,
        ["up", "--config", config],
        stdin=input,
        stdout=output,
        no_wait=true,
      )
      guard reader.read_until("\n") is Some(line) &&
        line.contains("Foreground session") else {
        fail("supervisor did not start")
      }
      let pid = detached_pid(directory)
      assert_true(@fs.exists("/proc/" + pid))
      writer.write("down\n")
      assert_eq(app.wait(), 0)
      assert_false(@fs.exists("/proc/" + pid))
      assert_true(unrelated.try_wait() is None)
    })
  })
}

///|
async test "restart replaces a stubborn service only after its detached child is gone" {
  guard @fs.exists("/proc/thread-self/children") else { return }
  let directory = @fs.tmpdir(prefix="moondevstack-restart-tree")
  defer @fs.rmdir(directory, recursive=true)
  let config = fixture_config(directory, "trap '' TERM; exec /bin/sleep 300")
  @async.with_timeout(15000, () => {
    @async.with_task_group(group => {
      let (input, writer) = @process.write_to_process()
      defer writer.close()
      let (reader, output) = @process.read_from_process()
      defer reader.close()
      let app = @process.spawn(
        group,
        cli,
        ["up", "--config", config],
        stdin=input,
        stdout=output,
        no_wait=true,
      )
      guard reader.read_until("\n") is Some(_) else {
        fail("supervisor did not start")
      }
      let previous = detached_pid(directory)
      for ;; {
        writer.write("status --json\n")
        guard reader.read_until("\n") is Some(line) else {
          fail("missing status")
        }
        if @json.parse(line) is [{ "phase": "Healthy", .. }] {
          break
        }
        @async.sleep(20)
      }
      writer.write("restart worker\n")
      guard reader.read_until("\n") is Some(line) &&
        line.contains("Restart requested") else {
        fail("restart rejected")
      }
      let replacement = for ;; {
        let pid = detached_pid(directory)
        if pid != previous {
          break pid
        }
        @async.sleep(30)
      }
      assert_false(@fs.exists("/proc/" + previous))
      assert_true(@fs.exists("/proc/" + replacement))
      writer.write("down\n")
      assert_eq(app.wait(), 0)
      assert_false(@fs.exists("/proc/" + replacement))
    })
  })
}

///|
async test "an abrupt supervisor exit closes the service ownership pipe" {
  guard @fs.exists("/proc/thread-self/children") else { return }
  let directory = @fs.tmpdir(prefix="moondevstack-lost-owner")
  defer @fs.rmdir(directory, recursive=true)
  let config = fixture_config(directory, "exec /bin/sleep 300")
  @async.with_timeout(12000, () => {
    @async.with_task_group(group => {
      let child = @process.spawn(
        group,
        cli,
        ["up", "--config", config],
        no_wait=true,
        cancel_handler=@process.hard_cancel(),
      )
      let pid = detached_pid(directory)
      assert_true(@fs.exists("/proc/" + pid))
      child.cancel()
      ignore(child.wait())
      while @fs.exists("/proc/" + pid) {
        @async.sleep(20)
      }
    })
  })
}

///|
async test "launcher preserves host executable search and the configured child environment" {
  guard @fs.exists("/proc/thread-self/children") else { return }
  let directory = @fs.tmpdir(prefix="moondevstack-executable-search")
  defer @fs.rmdir(directory, recursive=true)
  @fs.symlink(target="/bin/sh", directory + "/project-shell")
  let output = directory + "/env"
  let command = @json.ToJson::to_json([
    "project-shell", "-c", "printf '%s' \"$PATH\" > \"$1\"; exec /bin/sleep 0.2",
    "project-shell", output,
  ])
  let config : Json = {
    "services": {
      "probe": { "command": command, "env": { "PATH": "/service-path" } },
    },
  }
  let path = directory + "/stack.json"
  @fs.write_file(path, config.stringify())
  @async.with_timeout(6000, () => {
    assert_eq(
      @process.run(cli, ["up", "--config", path], extra_env={
        "PATH": directory,
      }),
      0,
    )
    assert_eq(@fs.read_file(output).text(), "/service-path")
  })
}

///|
async test "a failed root is cleaned up before the CLI reports its exit" {
  guard @fs.exists("/proc/thread-self/children") else { return }
  let directory = @fs.tmpdir(prefix="moondevstack-failed-root")
  defer @fs.rmdir(directory, recursive=true)
  let config = fixture_config(directory, "exit 7")
  @async.with_timeout(10000, () => {
    let (code, output) = @process.collect_stdout(cli, ["up", "--config", config])
    assert_eq(code, 1)
    assert_true(output.text().contains("\"exit_code\":7"))
    assert_false(@fs.exists("/proc/" + detached_pid(directory)))
  })
}
