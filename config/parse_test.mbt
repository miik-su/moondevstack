///|
test "configuration preserves argument boundaries" {
  let result = @config.parse(
    (
      #|{"services":{"api":{"command":["api","","one two",";echo no"],"health":{"type":"tcp","port":8080}}}}
    ),
  )
  assert_eq(result.services[0].command, ["api", "", "one two", ";echo no"])
  assert_eq(result.services[0].health, @config.Tcp("127.0.0.1", 8080))
}

///|
test "configuration rejects duplicates and unknown fields" {
  for
    bad in [
      (
        #|{"services":{"x":{"command":["a"]},"x":{"command":["b"]}}}
      ),
      (
        #|{"services":{"x":{"command":["a"],"commnad":["b"]}}}
      ),
      (
        #|{"services":{"x":{"command":["a"],"health":{"type":"tcp","port":0}}}}
      ),
    ] {
    try @config.parse(bad) catch {
      _ => ()
    } noraise {
      _ => fail("invalid configuration accepted")
    }
  }
}
