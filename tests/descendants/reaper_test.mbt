///|
let cli = "./_build/native/debug/build/cmd/moondev/moondev.exe"

///|
async fn fixture_config(directory : String, tail : String) -> String {
  let path = directory + "/stack.json"
  // setsid --fork makes the command a grandchild in a different session.
  // It ignores TERM so cleanup must actually reap a forced exit.
  let shell =
    #|/usr/bin/setsid --fork /bin/sh -c 'trap "" TERM; echo "$$" > "$1"; exec /bin/sleep 300' moondev "$1"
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
