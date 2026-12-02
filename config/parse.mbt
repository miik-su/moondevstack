///|
fn object(
  value : Json,
  path : String,
  allowed : Array[String],
) -> Map[String, Json] raise InvalidConfig {
  guard value is Object(fields) else {
    raise InvalidConfig(path, "expected object")
  }
  for key, _ in fields {
    if !allowed.contains(key) {
      raise InvalidConfig(path + "." + key, "unknown field")
    }
  }
  fields
}

///|
fn string(
  value : Json,
  path : String,
  empty~ : Bool = false,
) -> String raise InvalidConfig {
  guard value is String(text) &&
    (empty || text.length() > 0) &&
    !text.contains("\u0000") else {
    raise InvalidConfig(path, "expected string without NUL")
  }
  text
}

///|
fn strings(
  value : Json,
  path : String,
  empty~ : Bool = false,
) -> Array[String] raise InvalidConfig {
  guard value is Array(items) && items.length() <= 256 else {
    raise InvalidConfig(path, "expected array of at most 256 strings")
  }
  [
    for i, value in items => string(value, "\{path}[\{i}]", empty~)
  ]
}

///|
fn integer(
  value : Json,
  path : String,
  min : Int32,
  max : Int32,
) -> Int32 raise InvalidConfig {
  guard value is Number(n, ..) &&
    n >= min.to_double() &&
    n <= max.to_double() &&
    n == n.to_int().to_double() else {
    raise InvalidConfig(path, "expected integer between \{min} and \{max}")
  }
  n.to_int()
}

///|
fn parse_health(value : Json, path : String) -> Health raise InvalidConfig {
  let fields = object(value, path, ["type", "host", "port", "url"])
  match
    (
      fields.get("type"),
      fields.get("host"),
      fields.get("port"),
      fields.get("url"),
    ) {
    (Some(String("process")), None, None, None) => Process
    (Some(String("tcp")), host, Some(port), None) =>
      Tcp(
        string(host.unwrap_or(Json::string("127.0.0.1")), path + ".host"),
        integer(port, path + ".port", 1, 65535),
      )
    (Some(String("http")), None, None, Some(url)) => {
      let url = string(url, path + ".url")
      guard url.has_prefix("http://") || url.has_prefix("https://") else {
        raise InvalidConfig(path + ".url", "expected HTTP or HTTPS URL")
      }
      Http(url)
    }
    _ => raise InvalidConfig(path, "invalid health check fields")
  }
}

///|
fn parse_restart(value : Json, path : String) -> Restart raise InvalidConfig {
  let fields = object(value, path, ["policy", "max_attempts"])
  match (fields.get("policy"), fields.get("max_attempts")) {
    (Some(String("never")), None) => Never
    (Some(String("on-failure")), Some(n)) =>
      OnFailure(integer(n, path + ".max_attempts", 1, 20))
    _ =>
      raise InvalidConfig(
        path, "expected never or on-failure with max_attempts",
      )
  }
}

///|
fn identifier(name : String) -> Bool {
  name.length() > 0 &&
  name.length() <= 64 &&
  name.iter().all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' | '-'))
}

///|
fn parse_service(name : String, value : Json) -> Service raise InvalidConfig {
  let path = "services." + name
  guard identifier(name) else {
    raise InvalidConfig(path, "invalid service name")
  }
  let fields = object(value, path, [
    "command", "cwd", "depends_on", "env", "health", "restart", "startup_ms",
  ])
  let command = strings(
    fields.get("command").unwrap_or(Json::null()),
    path + ".command",
    empty=true,
  )
  guard command is [program, ..] && program.length() > 0 else {
    raise InvalidConfig(
      path + ".command",
      "expected an executable as first argument",
    )
  }
  let cwd = match fields.get("cwd") {
    Some(v) => Some(string(v, path + ".cwd"))
    None => None
  }
  let env = Map([])
  if fields.get("env") is Some(value) {
    guard value is Object(bindings) else {
      raise InvalidConfig(path + ".env", "expected object")
    }
    for key, value in bindings {
      guard key.length() > 0 &&
        key.iter().all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_')) else {
        raise InvalidConfig(path + ".env", "invalid environment variable name")
      }
      env[key] = string(value, path + ".env." + key, empty=true)
    }
  }
  {
    name,
    command,
    cwd,
    env,
    dependencies: strings(
      fields.get("depends_on").unwrap_or(Json::array([])),
      path + ".depends_on",
    ),
    health: match fields.get("health") {
      Some(v) => parse_health(v, path + ".health")
      None => Process
    },
    restart: match fields.get("restart") {
      Some(v) => parse_restart(v, path + ".restart")
      None => Never
    },
    startup_ms: integer(
      fields.get("startup_ms").unwrap_or(Json::number(10000)),
      path + ".startup_ms",
      100,
      300000,
    ),
  }
}

///|
/// Parse a JSON stack with strict fields, duplicate detection and bounded input.
/// ```mbt check
/// test {
///   let stack = @config.parse(
///     "{\"services\":{\"api\":{\"command\":[\"./api\"]}}}",
///   )
///   assert_eq(stack.services[0].name, "api")
/// }
/// ```
pub fn parse(input : StringView) -> Stack raise InvalidConfig {
  guard input.length() <= 262144 else {
    raise InvalidConfig("$", "configuration exceeds 256 Ki code units")
  }
  let value = @json.parse(
    input,
    max_nesting_depth=16,
    reject_duplicate_keys=true,
  ) catch {
    e => raise InvalidConfig("$", "invalid JSON: \{e}")
  }
  let root = object(value, "$", ["services", "parallelism"])
  guard root.get("services") is Some(Object(services)) &&
    services.length() > 0 &&
    services.length() <= 128 else {
    raise InvalidConfig("services", "expected 1 to 128 services")
  }
  {
    services: [
      for name, service in services => parse_service(name, service)
    ],
    parallelism: integer(
      root.get("parallelism").unwrap_or(Json::number(4)),
      "parallelism",
      1,
      32,
    ),
  }
}
