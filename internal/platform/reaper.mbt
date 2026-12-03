///|
pub extern "c" fn linux_reaper_available() -> Bool = "moondev_linux_reaper_available"

///|
extern "c" fn reaper_prepare() -> Bool = "moondev_reaper_prepare"

///|
extern "c" fn reaper_stopping() -> Bool = "moondev_reaper_stopping"

///|
#borrow(image, packed)
extern "c" fn reaper_spawn(
  image : Bytes,
  packed : Bytes,
  length : Int32,
) -> Int32 = "moondev_reaper_spawn"

///|
#borrow(marker)
extern "c" fn reaper_announce(marker : Bytes) -> Bool = "moondev_reaper_announce"

///|
extern "c" fn reaper_poll_root(root : Int32) -> Int32 = "moondev_reaper_poll_root"

///|
extern "c" fn reaper_stop_root(root : Int32, force : Bool) = "moondev_reaper_stop_root"

///|
extern "c" fn reaper_sweep() -> Int32 = "moondev_reaper_sweep"

///|
extern "c" fn reaper_tick() = "moondev_reaper_tick"

///|
extern "c" fn reaper_exit_signal(signal : Int32) = "moondev_reaper_exit_signal"

///|
fn launch_root(program : String, search_path : String, packed : Bytes) -> Int32 {
  if program.contains("/") {
    return reaper_spawn(
      @utf8.encode(program + "\u0000"),
      packed,
      packed.length(),
    )
  }
  for directory in search_path.split(":") {
    let candidate = if directory.length() == 0 {
      program
    } else {
      "\{directory}/\{program}"
    }
    let pid = reaper_spawn(
      @utf8.encode(candidate + "\u0000"),
      packed,
      packed.length(),
    )
    if pid != 0 {
      return pid
    }
  }
  0
}

///|
/// Run only in a dedicated helper process, before installing async signal handlers.
pub fn run_reaper(
  marker : String,
  search_path : String,
  argv : ArrayView[String],
) -> Int32 {
  guard !argv.is_empty() &&
    !marker.contains("\u0000") &&
    argv.iter().all(arg => !arg.contains("\u0000")) &&
    reaper_prepare() else {
    return 125
  }
  if reaper_stopping() {
    return 125
  }
  let packed = @utf8.encode(argv.to_owned().join("\u0000") + "\u0000")
  let root = launch_root(argv[0], search_path, packed)
  if root <= 0 {
    return 127
  }
  let announced = reaper_announce(@utf8.encode(marker + "\u0000"))
  let mut grace = -1
  let code = for ;; {
    let code = reaper_poll_root(root)
    if code != 256 {
      break code
    }
    if grace < 0 && (!announced || reaper_stopping()) {
      reaper_stop_root(root, false)
      grace = 60
    } else if grace == 0 {
      reaper_stop_root(root, true)
    } else if grace > 0 {
      grace -= 1
    }
    reaper_tick()
  }
  // The helper must remain alive until the kernel reports no children. This
  // lets it adopt and clean up descendants after their parents are stopped.
  let mut reported = false
  for ;; {
    let state = reaper_sweep()
    if state == 0 {
      break
    }
    if state < 0 && !reported {
      println("MoonDevStack reaper: could not enumerate children, retrying")
      reported = true
    }
    reaper_tick()
  }
  if !announced {
    return 125
  }
  if code < 0 {
    reaper_exit_signal(-code)
  }
  code
}
