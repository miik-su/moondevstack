///|
test "history rolls over and filters before applying limit" {
  let buffer = @logging.Buffer::new(2)
  buffer.append({ service: "a", stream: "stdout", elapsed_ms: 0L, text: "old", })
  buffer.append({ service: "a", stream: "stderr", elapsed_ms: 1L, text: "new", })
  buffer.append({
    service: "b",
    stream: "stdout",
    elapsed_ms: 2L,
    text: "other",
  })
  assert_eq(buffer.dropped(), 1L)
  assert_eq(buffer.recent(Some("a"), 1)[0].text, "new")
}
