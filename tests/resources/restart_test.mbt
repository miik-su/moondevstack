///|
async test "repeated restarts reap all direct children and release their descriptors" {
  guard @fs.exists("/proc/self/fd") else { return }
  let stack = @config.parse(
    (
      #|{"services":{"worker":{"command":["/bin/sh","-c","printf '%s\\n' \"$$\"; exec /bin/sleep 30"]}}}
    ),
  )
  let warmup = @supervisor.Session::new(stack)
  assert_true(
    @async.with_timeout(2000, () => {
      warmup.run(interact=session => {
        while session.logs(Some("worker"), 1).is_empty() {
          @async.sleep(10)
        }
        session.stop()
      })
    }),
  )
  let before = @fs.readdir("/proc/self/fd").length()
  let session = @supervisor.Session::new(stack)
  assert_true(
    @async.with_timeout(15000, () => {
      session.run(interact=session => {
        for starts in 1..<=25 {
          while session.status()[0].starts < starts ||
                !(session.status()[0].phase is Healthy) ||
                session.logs(Some("worker"), 25).length() < starts {
            @async.sleep(10)
          }
          if starts < 25 {
            assert_true(session.restart("worker"))
          }
        }
        session.stop()
      })
    }),
  )
  let entries = session.logs(Some("worker"), 25)
  assert_eq(entries.length(), 25)
  for entry in entries {
    assert_true(entry.text.iter().all(c => c is ('0'..<='9')))
    assert_false(@fs.exists("/proc/" + entry.text))
  }
  let after = @fs.readdir("/proc/self/fd").length()
  assert_true(
    after <= before,
    msg="open descriptors grew from \{before} to \{after}",
  )
}
