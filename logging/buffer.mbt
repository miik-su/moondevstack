///|
#derive(ToJson)
pub(all) struct Entry {
  service : String
  stream : String
  elapsed_ms : Int64
  text : String
}

///|
/// Fixed-capacity history shared by both output streams.
pub struct Buffer {
  entries : FixedArray[Entry?]
  mut next : Int32
  mut count : Int32
  mut dropped : Int64
}

///|
/// Create a log buffer, clamping capacity to 1–4096 records.
/// ```mbt check
/// test {
///   assert_eq(@logging.Buffer::new(100).recent(None, 10).length(), 0)
/// }
/// ```
pub fn Buffer::new(capacity : Int32) -> Buffer {
  {
    entries: FixedArray::make(capacity.max(1).min(4096), None),
    next: 0,
    count: 0,
    dropped: 0L,
  }
}

///|
pub fn Buffer::append(self : Buffer, entry : Entry) -> Unit {
  let entry = {
    ..entry,
    text: if entry.text.length() > 4096 {
      "[oversized output omitted]"
    } else {
      entry.text
    },
  }
  self.entries[self.next] = Some(entry)
  self.next = (self.next + 1) % self.entries.length()
  if self.count < self.entries.length() {
    self.count += 1
  } else {
    self.dropped += 1L
  }
}

///|
pub fn Buffer::dropped(self : Buffer) -> Int64 {
  self.dropped
}

///|
pub fn Buffer::recent(
  self : Buffer,
  service : String?,
  limit : Int32,
) -> Array[Entry] {
  let result = []
  let capacity = self.entries.length()
  for offset in 1..<=self.count {
    if result.length() >= limit {
      break
    }
    if self.entries[(self.next + capacity - offset) % capacity] is Some(entry) &&
      (service is None || service == Some(entry.service)) {
      result.push(entry)
    }
  }
  result.rev()
}
