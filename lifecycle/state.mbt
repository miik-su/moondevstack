///|
#derive(Debug, Eq, ToJson)
pub(all) enum Phase {
  Pending
  Starting
  Running
  Healthy
  Unhealthy
  Backoff
  Stopping
  Stopped
  Failed
  Blocked
}

///|
/// Check a proposed service lifecycle transition.
/// ```mbt check
/// test {
///   assert_true(
///     @lifecycle.transition_allowed(@lifecycle.Pending, @lifecycle.Starting),
///   )
/// }
/// ```
pub fn transition_allowed(from : Phase, to : Phase) -> Bool {
  match (from, to) {
    (Pending, Starting | Blocked | Stopping)
    | (Starting, Running | Failed | Stopping)
    | (Running, Healthy | Unhealthy | Stopped | Failed | Stopping)
    | (Healthy, Unhealthy | Stopped | Failed | Stopping)
    | (Unhealthy, Failed | Stopping)
    | (Failed, Backoff | Stopping)
    | (Backoff, Starting | Blocked | Stopping)
    | (Blocked, Stopping)
    | (Stopping, Stopped)
    | (Stopped, Pending) => true
    _ => false
  }
}

///|
/// Return a capped backoff in milliseconds for the next retry.
/// ```mbt check
/// test {
///   assert_eq(@lifecycle.retry_delay(@config.OnFailure(2), 1), Some(500))
/// }
/// ```
pub fn retry_delay(policy : @config.Restart, retries_used : Int32) -> Int32? {
  guard policy is OnFailure(limit) && retries_used >= 0 && retries_used < limit else {
    return None
  }
  Some((250 << retries_used.min(5)).min(5000))
}
