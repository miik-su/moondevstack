///|
test "backoff is capped and exhausts its budget" {
  assert_eq(@lifecycle.retry_delay(@config.Never, 0), None)
  assert_eq(@lifecycle.retry_delay(@config.OnFailure(2), 2), None)
  assert_eq(@lifecycle.retry_delay(@config.OnFailure(20), 19), Some(5000))
  assert_false(
    @lifecycle.transition_allowed(@lifecycle.Stopping, @lifecycle.Starting),
  )
}
