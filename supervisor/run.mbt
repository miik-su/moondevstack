///|
async fn attempt(session : Session, slot : Slot, epoch : Int64) -> Unit {
  @async.with_task_group(group => {
    let (child, drain_logs) = @platform.spawn(
      group,
      slot.service,
      session.history,
      epoch,
      linux_launcher?=session.linux_launcher,
    )
    slot.set_phase(Running)
    if !@platform.ready(child, slot.service) {
      if child.try_wait() is Some(code) {
        slot.exit_code = Some(code)
        slot.reason = Some("process exited before readiness")
      } else {
        slot.set_phase(Unhealthy)
        slot.reason = Some("readiness check timed out")
        child.cancel()
        slot.exit_code = Some(child.wait())
      }
      slot.set_phase(Failed)
    } else {
      slot.set_phase(Healthy)
      match @platform.monitor(child, slot.service.health) {
        Some(code) => {
          slot.exit_code = Some(code)
          if code == 0 {
            slot.set_phase(Stopped)
          } else {
            slot.reason = Some("process exited with nonzero status")
            slot.set_phase(Failed)
          }
        }
        None => {
          slot.set_phase(Unhealthy)
          slot.reason = Some("service failed three consecutive health checks")
          child.cancel()
          slot.exit_code = Some(child.wait())
          slot.set_phase(Failed)
        }
      }
    }
    drain_logs()
  }) catch {
    _ =>
      // OS errors may include environment values or executable arguments.
      if slot.phase is (Starting | Running | Healthy | Unhealthy) {
        slot.reason = Some(
          "could not launch or monitor process; check executable and working directory",
        )
        slot.set_phase(Failed)
      }
  }
}

///|
async fn stop_slot(slot : Slot) -> Unit {
  let stopped = slot.phase is Stopped
  if !stopped {
    slot.set_phase(Stopping)
  }
  if slot.task is Some(task) {
    task.cancel()
    task.wait() catch {
      @async.WaitedTaskAlreadyCancelled => ()
      e => raise e
    }
    slot.task = None
  }
  if !stopped {
    slot.set_phase(Stopped)
  }
}

///|
fn terminal(slot : Slot) -> Bool {
  slot.phase is (Stopped | Blocked) ||
  (
    slot.phase is Failed &&
    slot.task is None &&
    @lifecycle.retry_delay(slot.service.restart, slot.retries) is None
  )
}

///|
fn reap_or_schedule_retry(slot : Slot, now : Int64) -> Unit raise {
  if slot.task is Some(task) && task.try_wait() is Some(_) {
    slot.task = None
  }
  if slot.phase is Failed &&
    slot.task is None &&
    @lifecycle.retry_delay(slot.service.restart, slot.retries) is Some(delay) {
    slot.retries += 1
    slot.retry_at = now + delay.to_int64()
    slot.set_phase(Backoff)
  }
}

///|
/// Run one foreground session until stopped or until every service terminates.
/// Returns false if any service exhausted its startup or recovery attempts.
pub async fn Session::run(
  self : Session,
  interact? : async (Session) -> Unit,
) -> Bool {
  guard !self.used else { return false }
  self.used = true
  let epoch = @async.now()
  let mut succeeded = true
  @async.with_task_group(group => {
    if interact is Some(control) {
      group.spawn_bg(no_wait=true, () => control(self))
    }
    while !self.shutdown {
      let now = @async.now()
      let mut starting = 0
      for _, slot in self.slots {
        reap_or_schedule_retry(slot, now)
        if slot.phase is (Starting | Running | Unhealthy) {
          starting += 1
        }
      }
      for wave in self.waves {
        for name in wave {
          let slot = self.slots[name]
          if slot.restart_requested {
            slot.restart_requested = false
            stop_slot(slot)
            slot.retries = 0
            slot.set_phase(Pending)
            slot.retry_at = 0L
          }
          let eligible = slot.phase is (Pending | Backoff)
          if !eligible || self.shutdown {
            continue
          }
          let deps = slot.service.dependencies
          if deps.iter().any(dep => terminal(self.slots[dep])) {
            slot.reason = Some("a dependency terminated before readiness")
            slot.set_phase(Blocked)
          } else if starting < self.parallelism &&
            now >= slot.retry_at &&
            deps.iter().all(dep => self.slots[dep].phase is Healthy) {
            slot.set_phase(Starting)
            slot.starts += 1
            slot.exit_code = None
            slot.reason = None
            slot.retry_at = 0L
            slot.task = Some(
              group.spawn(no_wait=true, () => attempt(self, slot, epoch)),
            )
            starting += 1
          }
        }
      }
      if self.slots.iter().all(pair => terminal(pair.1) && pair.1.task is None) {
        break
      }
      @async.sleep(25)
    }
    succeeded = self.slots
      .iter()
      .all(pair => !(pair.1.phase is (Failed | Blocked)))
    if self.shutdown {
      for wave in self.waves.rev() {
        @async.with_task_group(stops => {
          for name in wave {
            let slot = self.slots[name]
            stops.spawn_bg(() => stop_slot(slot))
          }
        })
      }
    }
  })
  succeeded
}
