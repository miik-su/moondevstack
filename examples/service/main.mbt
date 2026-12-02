///|
async fn main {
  match @env.args()[1:] {
    ["crash"] => {
      println("Simulated demo failure")
      @env.exit(7)
    }
    [name, port_text] => {
      let port = @string.parse_int(port_text)
      let address = @socket.Addr::new(0x7f000001, port)
      let server = @http.Server(address)
      defer server.close()
      println("\{name} listening at \{server.addr.to_string()}")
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
