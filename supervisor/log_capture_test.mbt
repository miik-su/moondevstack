///|
async test "child stdout and stderr are drained and configured secrets are hidden" {
  let command = match @env.get_env_var("SystemRoot") {
    Some(root) =>
      [
        root + "\\System32\\cmd.exe",
        "/d",
        "/c",
        "echo ordinary-output& echo %MOONDEV_TEST_TOKEN% 1>&2",
      ]
    None =>
      [
        "/bin/sh", "-c", "printf 'ordinary-output\\n'; printf '%s' \"$MOONDEV_TEST_TOKEN\" >&2",
      ]
  }
  let producer = {
    ..service("producer", command),
    env: { "MOONDEV_TEST_TOKEN": "secret-59431" },
  }
  let session = @supervisor.Session::new({
    services: [producer],
    parallelism: 1,
  })
  ignore(@async.with_timeout(5000, () => session.run()))
  let lines = session.logs(Some("producer"), 5)
  assert_true(
    lines
    .iter()
    .any(line => line.stream == "stdout" && line.text == "ordinary-output"),
  )
  assert_true(
    lines
    .iter()
    .any(line => {
      line.stream == "stderr" && line.text.has_prefix("[output containing")
    }),
  )
  assert_false(lines.iter().any(line => line.text.contains("secret-59431")))
}
