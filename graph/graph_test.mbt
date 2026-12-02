///|
test "dependencies gate fan-in even when declared later" {
  let input =
    #|{"services":{"api":{"command":["api"],"depends_on":["db","cache"]},"db":{"command":["db"]},"cache":{"command":["cache"]}}}
  assert_eq(@graph.plan(@config.parse(input)).waves(), [
    ["db", "cache"],
    ["api"],
  ])
}

///|
test "cycle reports path" {
  let input =
    #|{"services":{"a":{"command":["a"],"depends_on":["b"]},"b":{"command":["b"],"depends_on":["a"]}}}
  try @graph.plan(@config.parse(input)) catch {
    e => assert_eq(e.to_string(), "dependency cycle: a -> b -> a")
  } noraise {
    _ => fail("cycle accepted")
  }
}
