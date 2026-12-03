///|
async fn main {
  match @env.args()[1:] {
    ["soak-logs"] => {
      let line = "moondev soak ".repeat(78) + "\n"
      let batch = line.repeat(8)
      for ;; {
        @stdio.stdout.write(batch)
        @stdio.stderr.write(batch)
        @async.sleep(40)
      }
    }
    ["crash"] => {
      @stdio.stdout.write("Simulated demo failure\n")
      @env.exit(7)
    }
    [name, port_text] => {
      let port = @string.parse_int(port_text)
      let address = @socket.Addr::new(0x7f000001, port)
      let server = @http.Server(address)
      defer server.close()
      @stdio.stdout.write("\{name} listening at \{server.addr.to_string()}\n")
      server.run_forever(
        (request, _body, connection) => {
          connection.send_response(200, "OK")
          connection.write_string("\{name} is serving \{request.path}\n")
          connection.end_response()
        },
        allow_failure=true,
      )
    }
    _ => {
      println("usage: service <name> <port> or service crash")
      @env.exit(2)
    }
  }
}
