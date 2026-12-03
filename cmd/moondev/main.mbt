///|
let help : String =
  #|moondev <command>
  #|  check [--config FILE]                 Validate configuration and dependencies
  #|  graph [--config FILE] [--format json|dot]
  #|  up [--config FILE] [--instance DIR]   Run the foreground supervisor
  #|  status|logs|restart|down --instance DIR   Control a running POSIX instance
  #|  doctor                               Check local runtime prerequisites
  #|In the foreground session, enter status [--json], logs [--service NAME],
  #|restart NAME, or down. Ctrl-C also requests process cancellation.

///|
#derive(Debug)
suberror Usage {
  Usage(String)
}

///|
fn parse_options(
  args : ArrayView[String],
  allowed : Array[String],
) -> Map[String, String] raise Usage {
  let options = Map([])
  for rest = args {
    match rest {
      [] => break
      [key, value, .. tail] if allowed.contains(key) &&
        !options.contains(key) &&
        value != "" &&
        !value.has_prefix("--") => {
        options[key] = value
        continue tail
      }
      _ => raise Usage("invalid or repeated option")
    }
  }
  options
}

///|
async fn read_stack(path : String) -> @config.Stack {
  guard @fs.kind(path) is Regular else {
    raise Usage("configuration must be a regular file")
  }
  let source = @fs.open(path, mode=ReadOnly)
  defer source.close()
  guard source.kind() is Regular else {
    raise Usage("configuration must be a regular file")
  }
  let buffer = FixedArray::make(262145, b'\x00')
  let size = for offset = 0; offset < buffer.length(); {
    let count = source.read(buffer, offset~, max_len=buffer.length() - offset)
    if count == 0 {
      break offset
    }
    continue offset + count
  } nobreak {
    buffer.length()
  }
  if size > 262144 {
    raise Usage("configuration exceeds 256 KiB")
  }
  @config.parse(
    @utf8.decode(Bytes::from_array([ for i in 0..<size => buffer[i] ])),
  )
}

///|
async fn output_line(message : String) -> Unit {
  @stdio.stdout.write(message + "\n")
}

///|
async fn dot_graph(stack : @config.Stack) -> Unit {
  output_line("digraph moondevstack {")
  for service in stack.services {
    output_line("  \"\{service.name}\";")
    for dependency in service.dependencies {
      output_line("  \"\{dependency}\" -> \"\{service.name}\";")
    }
  }
  output_line("}")
}

///|
async fn command(args : ArrayView[String]) -> Int32 {
  match args {
    [] | ["help"] | ["--help"] => {
      output_line(help)
      0
    }
    ["doctor"] => {
      let cwd = @env.current_dir()
      let exists = cwd is Some(path) && @fs.can_read(path)
      let result : Json = {
        "native": true,
        "cwd_readable": exists,
        "config_readable": @fs.can_read("moondev.json"),
      }
      output_line(result.stringify())
      if exists {
        0
      } else {
        1
      }
    }
    ["status" | "logs" | "restart" | "down", ..] => remote_command(args)
    ["check" | "config-check" | "graph" | "up" as verb, .. tail] => {
      let allowed = if verb == "graph" {
        ["--config", "--format"]
      } else if verb == "up" {
        ["--config", "--instance"]
      } else {
        ["--config"]
      }
      let opts = parse_options(tail, allowed)
      let format = opts.get("--format").unwrap_or("json")
      if !(format is ("json" | "dot")) {
        raise Usage("expected --format json or dot")
      }
      let stack = read_stack(opts.get("--config").unwrap_or("moondev.json"))
      let plan = @graph.plan(stack)
      match verb {
        "graph" => {
          if format == "dot" {
            dot_graph(stack)
          } else {
            output_line(@json.ToJson::to_json(plan.waves()).stringify())
          }
          0
        }
        "up" => {
          let linux_launcher = if @platform.linux_reaper_available() {
            Some(@fs.realpath("/proc/self/exe"))
          } else {
            None
          }
          let session = @supervisor.Session::new(stack, linux_launcher?)
          let result = @async.handle_cancellation(() => {
            match opts.get("--instance") {
              Some(directory) => run_with_instance(session, directory)
              None => {
                output_line(
                  "Foreground session started. Enter help for controls.",
                )
                session.run(interact=control)
              }
            }
          })
          if result is Some(_) {
            output_line(@json.ToJson::to_json(session.status()).stringify())
          }
          match result {
            Some(true) => 0
            Some(false) => 1
            None => 130
          }
        }
        _ => {
          output_line("Configuration and dependency graph are valid")
          0
        }
      }
    }
    _ => raise Usage("unknown command or invalid arguments; run moondev --help")
  }
}

///|
async fn main {
  let args = @env.args()
  if args[1:] is ["--internal-linux-reaper", marker, search_path, .. child] {
    @env.exit(@platform.run_reaper(marker, search_path, child))
  }
  @signal.set_global_cancellation_signals([SIGINT, SIGTERM])
  let code = command(args[1:]) catch {
    Usage(message) => {
      @stdio.stderr.write(message + "\n")
      2
    }
    err => {
      @stdio.stderr.write(err.to_string() + "\n")
      1
    }
  }
  if code != 0 {
    @env.exit(code)
  }
}
