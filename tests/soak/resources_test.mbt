///|
struct Sample {
  rss_kib : Int32
  fds : Int32
  threads : Int32
}

///|
async fn sample_process(pid : Int32) -> Sample {
  let path = "/proc/\{pid}"
  let status = @fs.read_file(path + "/status").text()
  for line in status.split("\n") {
    if line.has_prefix("VmRSS:") {
      let number = line[6:].trim().split(" ").next().unwrap()
      return {
        rss_kib: @string.parse_int(number),
        fds: @fs.readdir(path + "/fd").length(),
        threads: @fs.readdir(path + "/task").length(),
      }
    }
  }
  fail("process \{pid} has no resident memory sample")
}

///|
async fn only_child(parent : Int32) -> Int32 {
  let tasks = "/proc/\{parent}/task"
  for ;; {
    let children = Map([])
    for tid in @fs.readdir(tasks) {
      let list = @fs.read_file(tasks + "/" + tid + "/children").text() catch {
        _ => ""
      }
      for word in list.trim().split(" ") {
        if word.length() > 0 {
          children[@string.parse_int(word)] = ()
        }
      }
    }
    if children.length() == 1 {
      for pid, _ in children {
        return pid
      }
    }
    @async.sleep(25)
  }
}

///|
fn check_resources(
  name : String,
  baseline : Sample,
  peak : Sample,
  rss_budget_kib : Int32,
) -> Unit raise {
  println(
    "\{name}: RSS \{baseline.rss_kib} -> peak \{peak.rss_kib} KiB, FDs \{baseline.fds} -> \{peak.fds}, threads \{baseline.threads} -> \{peak.threads}",
  )
  assert_true(
    peak.rss_kib <= baseline.rss_kib + rss_budget_kib,
    msg=name + " resident memory exceeded its budget",
  )
  assert_true(
    peak.fds <= baseline.fds + 2,
    msg=name + " open descriptors kept increasing",
  )
  assert_true(
    peak.threads <= baseline.threads + 2,
    msg=name + " thread count kept increasing",
  )
}

///|
fn max_sample(a : Sample, b : Sample) -> Sample {
  {
    rss_kib: a.rss_kib.max(b.rss_kib),
    fds: a.fds.max(b.fds),
    threads: a.threads.max(b.threads),
  }
}

///|
async fn control(cli : String, instance : String, args : Array[String]) -> Json {
  let (code, output) = @process.collect_stdout(
    cli,
    [..args, "--instance", instance],
  )
  assert_eq(code, 0)
  @json.parse(output.text())
}

///|
async fn log_sample(cli : String, instance : String) -> Int32 {
  guard control(cli, instance, ["logs", "--service", "producer"])
    is { "dropped": String(dropped), "entries": Array(entries), .. } else {
    fail("log command returned an invalid sample")
  }
  assert_eq(entries.length(), 50)
  assert_true(entries.iter().all(item => item is { "service": "producer", .. }))
  @string.parse_int(dropped)
}

///|
async test "sustained Linux log traffic keeps process resources bounded" {
  guard @env.get_env_var("MOONDEVSTACK_SOAK_SECONDS") is Some(value) else {
    return
  }
  assert_true(@fs.exists("/proc/thread-self/children"))
  let duration = @string.parse_int(value)
  assert_true(duration >= 60 && duration <= 7200)
  let cli = "./_build/native/debug/build/cmd/moondev/moondev.exe"
  let directory = @fs.tmpdir(prefix="moondevstack-soak")
  defer @fs.rmdir(directory, recursive=true)
  let instance = directory + "/instance"
  let config = directory + "/stack.json"
  @fs.write_file(
    config,
    (
      #|{"services":{"producer":{"command":["./_build/native/debug/build/examples/service/service.exe","soak-logs"]}}}
    ),
  )
  @async.with_timeout((duration + 40) * 1000, () => {
    @async.with_task_group(group => {
      let (stdin, input) = @process.write_to_process()
      defer input.close()
      let (reader, stdout) = @process.read_from_process()
      defer reader.close()
      let app = @process.spawn(
        group,
        cli,
        ["up", "--config", config, "--instance", instance],
        stdin~,
        stdout~,
        no_wait=true,
      )
      guard reader.read_until("\n") is Some(line) &&
        line.contains("Foreground session") else {
        fail("soak supervisor did not start")
      }
      @async.sleep(10000)
      let reaper = only_child(app.pid)
      let producer = only_child(reaper)
      let processes = [
        ("supervisor", app.pid, 24576),
        ("reaper", reaper, 8192),
        ("producer", producer, 8192),
      ]
      let first_dropped = log_sample(cli, instance)
      assert_true(first_dropped > 0)
      let start = [ for item in processes => sample_process(item.1) ]
      let peak = start.copy()
      let deadline = @async.now() + duration.to_int64() * 1000L
      let mut dropped = first_dropped
      while @async.now() < deadline {
        @async.sleep(5000)
        assert_true(
          control(cli, instance, ["status", "--json"])
          is [{ "name": "producer", "phase": "Healthy", "starts": 1, .. }],
        )
        dropped = log_sample(cli, instance)
        for index, item in processes {
          peak[index] = max_sample(peak[index], sample_process(item.1))
        }
      }
      let (code, _) = @process.collect_stdout(cli, [
        "down", "--instance", instance,
      ])
      assert_eq(code, 0)
      assert_eq(app.wait(), 0)
      assert_false(@fs.exists(instance))
      for index, item in processes {
        assert_false(@fs.exists("/proc/\{item.1}"))
        check_resources(item.0, start[index], peak[index], item.2)
      }
      println(
        "soak: \{duration}s after warmup, \{dropped - first_dropped} newly discarded log lines",
      )
      assert_true(dropped - first_dropped >= duration * 60)
    })
  })
}
