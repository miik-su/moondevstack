///|
#derive(Debug)
pub suberror InvalidGraph {
  InvalidGraph(String)
}

///|
pub impl Show for InvalidGraph with fn output(self, logger) {
  let InvalidGraph(message) = self
  logger.write_string(message)
}

///|
/// Validated, deterministic startup waves. Reverse the waves for shutdown.
pub struct Plan {
  waves : Array[Array[String]]
}

///|
pub fn Plan::waves(self : Plan) -> Array[Array[String]] {
  self.waves.map(wave => wave.copy())
}

///|
fn visit(
  name : String,
  services : Map[String, @config.Service],
  done : Map[String, Int32],
  path : Array[String],
  active : Map[String, Int32],
) -> Int32 raise InvalidGraph {
  if done.get(name) is Some(depth) {
    return depth
  }
  if active.get(name) is Some(index) {
    let cycle = path[index:].to_owned()
    cycle.push(name)
    raise InvalidGraph("dependency cycle: " + cycle.join(" -> "))
  }
  active[name] = path.length()
  path.push(name)
  let mut depth = 0
  for dep in services[name].dependencies {
    depth = depth.max(1 + visit(dep, services, done, path, active))
  }
  ignore(path.pop())
  active.remove(name)
  done[name] = depth
  depth
}

///|
/// Resolve dependencies and reject missing references, duplicates and cycles.
/// ```mbt check
/// test {
///   let stack = @config.parse("{\"services\":{\"api\":{\"command\":[\"api\"]}}}")
///   assert_eq(@graph.plan(stack).waves(), [["api"]])
/// }
/// ```
pub fn plan(stack : @config.Stack) -> Plan raise InvalidGraph {
  let services = Map([])
  for service in stack.services {
    if services.contains(service.name) {
      raise InvalidGraph("duplicate service: " + service.name)
    }
    services[service.name] = service
  }
  for service in stack.services {
    let seen = Map([])
    for dep in service.dependencies {
      if !services.contains(dep) {
        raise InvalidGraph("\{service.name}: missing dependency \{dep}")
      }
      if seen.contains(dep) {
        raise InvalidGraph("\{service.name}: duplicate dependency \{dep}")
      }
      seen[dep] = ()
    }
  }
  let depth_by_name = Map([])
  let waves = []
  let path = []
  let active = Map([])
  for service in stack.services {
    let depth = visit(service.name, services, depth_by_name, path, active)
    while waves.length() <= depth {
      waves.push([])
    }
    waves[depth].push(service.name)
  }
  { waves, }
}
