///|
struct Slot {
  service : @config.Service
  mut phase : @lifecycle.Phase
  mut starts : Int32
  mut retries : Int32
  mut exit_code : Int32?
  mut reason : String?
  mut task : @async.Task[Unit]?
  mut retry_at : Int64
  mut restart_requested : Bool
}

///|
#derive(ToJson)
pub(all) struct Status {
  name : String
  phase : @lifecycle.Phase
  starts : Int32
  retries : Int32
  exit_code : Int32?
  reason : String?
}

///|
pub struct Session {
  slots : Map[String, Slot]
  waves : Array[Array[String]]
  parallelism : Int32
  history : @logging.Buffer
  linux_launcher : String?
  mut shutdown : Bool
  mut used : Bool
}

///|
/// Validate dependencies before allocating a foreground supervisor.
/// On Linux, pass the absolute moondev executable as linux_launcher to own
/// each service tree in a separate child subreaper.
pub fn Session::new(
  stack : @config.Stack,
  linux_launcher? : String,
) -> Session raise @graph.InvalidGraph {
  let waves = @graph.plan(stack).waves()
  let slots = Map([])
  for service in stack.services {
    // Take an owned snapshot so caller mutations cannot change the startup plan.
    let service = {
      ..service,
      command: service.command.copy(),
      dependencies: service.dependencies.copy(),
      env: Map::from_iter(service.env.iter()),
    }
    slots[service.name] = {
      service,
      phase: Pending,
      starts: 0,
      retries: 0,
      exit_code: None,
      reason: None,
      task: None,
      retry_at: 0L,
      restart_requested: false,
    }
  }
  {
    slots,
    waves,
    parallelism: stack.parallelism.max(1).min(32),
    history: @logging.Buffer::new(1024),
    linux_launcher,
    shutdown: false,
    used: false,
  }
}

///|
pub fn Session::status(self : Session) -> Array[Status] {
  [
    for name, slot in self.slots => {
      {
        name,
        phase: slot.phase,
        starts: slot.starts,
        retries: slot.retries,
        exit_code: slot.exit_code,
        reason: slot.reason,
      }
    }
  ]
}

///|
pub fn Session::logs(
  self : Session,
  service : String?,
  limit : Int32,
) -> Array[@logging.Entry] {
  self.history.recent(service, limit)
}

///|
pub fn Session::dropped_logs(self : Session) -> Int64 {
  self.history.dropped()
}

///|
pub fn Session::stop(self : Session) -> Unit {
  self.shutdown = true
}

///|
pub fn Session::restart(self : Session, name : String) -> Bool {
  guard !self.shutdown &&
    self.slots.get(name) is Some(slot) &&
    slot.phase is Healthy else {
    return false
  }
  slot.restart_requested = true
  true
}

///|
fn Slot::set_phase(self : Slot, phase : @lifecycle.Phase) -> Unit {
  guard @lifecycle.transition_allowed(self.phase, phase) else {
    abort("invalid supervisor transition")
  }
  self.phase = phase
}
