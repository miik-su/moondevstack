///|
test "every dependency precedes its consumer across generated DAGs" {
  for seed in 0..<24 {
    let count = 12
    let services : Array[@config.Service] = [
      for i in 0..<count => {
        {
          name: "service-\{i}",
          command: ["unused"],
          cwd: None,
          dependencies: [
            for j in 0..<i if (i * 11 + j * 19 + seed * 7) % 13 < 4 => {
              "service-\{j}"
            }
          ],
          env: Map([]),
          health: Process,
          restart: Never,
          startup_ms: 100,
        }
      }
    ]
    let stack : @config.Stack = { services: services.rev(), parallelism: 4, }
    let levels = Map([])
    for index, wave in @graph.plan(stack).waves() {
      for name in wave {
        assert_false(levels.contains(name))
        levels[name] = index
      }
    }
    assert_eq(levels.length(), count)
    for service in services {
      for dep in service.dependencies {
        assert_true(levels[dep] < levels[service.name])
      }
    }
  }
}
