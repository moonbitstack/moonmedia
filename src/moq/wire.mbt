///|
/// RFC 9000 / IETF MOQT variable-length integer encoding (1, 2, 4, or 8 bytes).
pub fn write_varint(buf : @buffer.Buffer, v : UInt64) -> Unit {
  if v <= 0x3FUL {
    buf.write_byte((v & 0x3FUL).to_byte())
  } else if v <= 0x3FFFUL {
    buf.write_byte((0x40UL | ((v >> 8) & 0x3FUL)).to_byte())
    buf.write_byte((v & 0xFFUL).to_byte())
  } else if v <= 0x3FFFFFFFUL {
    buf.write_byte((0x80UL | ((v >> 24) & 0x3FUL)).to_byte())
    buf.write_byte(((v >> 16) & 0xFFUL).to_byte())
    buf.write_byte(((v >> 8) & 0xFFUL).to_byte())
    buf.write_byte((v & 0xFFUL).to_byte())
  } else {
    buf.write_byte((0xC0UL | ((v >> 56) & 0x3FUL)).to_byte())
    for shift in [48, 40, 32, 24, 16, 8, 0] {
      buf.write_byte(((v >> shift) & 0xFFUL).to_byte())
    }
  }
}

///|
/// Decode a QUIC/MOQT variable-length integer at `offset`.
/// Returns `(value, next_offset)`.
pub fn read_varint(
  data : BytesView,
  offset : Int32,
) -> (UInt64, Int32) raise @spec.MediaError {
  if offset >= data.length() {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let first = data[offset].to_int()
  let prefix = (first >> 6) & 0x03
  let width = 1 << prefix
  if offset + width > data.length() {
    raise @spec.MediaError::Truncated(need=width, got=data.length() - offset)
  }
  let mut v = (first & 0x3F).to_uint64()
  for i in 1..<width {
    v = (v << 8) | data[offset + i].to_int().to_uint64()
  }
  (v, offset + width)
}

///|
pub fn write_bytes(buf : @buffer.Buffer, data : BytesView) -> Unit {
  write_varint(buf, data.length().to_uint64())
  buf.write_bytesview(data)
}

///|
pub fn read_bytes(
  data : BytesView,
  offset : Int32,
) -> (Bytes, Int32) raise @spec.MediaError {
  let (len64, pos) = read_varint(data, offset)
  let len = len64.to_int()
  if len < 0 || pos + len > data.length() {
    raise @spec.MediaError::Truncated(need=len, got=data.length() - pos)
  }
  (data[pos:pos + len].to_owned(), pos + len)
}

///|
pub fn write_string(buf : @buffer.Buffer, s : StringView) -> Unit {
  let b = @utf8.encode(s)
  write_bytes(buf, b[:])
}

///|
pub fn read_string(
  data : BytesView,
  offset : Int32,
) -> (String, Int32) raise @spec.MediaError {
  let (b, next) = read_bytes(data, offset)
  (@utf8.decode_lossy(b[:]), next)
}

///|
/// MOQT track ns tuple (array of UTF-8 byte components).
#derive(Eq, Hash, @debug.Debug)
pub(all) struct TrackNamespace {
  parts : Array[String]
}

///|
pub fn TrackNamespace::new(parts : Array[String]) -> TrackNamespace {
  { parts, }
}

///|
pub fn write_namespace(buf : @buffer.Buffer, ns : TrackNamespace) -> Unit {
  write_varint(buf, ns.parts.length().to_uint64())
  for p in ns.parts {
    write_string(buf, p[:])
  }
}

///|
pub fn read_namespace(
  data : BytesView,
  offset : Int32,
) -> (TrackNamespace, Int32) raise @spec.MediaError {
  let (n64, pos0) = read_varint(data, offset)
  let mut pos = pos0
  let n = n64.to_int()
  let parts : Array[String] = []
  for _ in 0..<n {
    let (s, next) = read_string(data, pos)
    parts.push(s)
    pos = next
  }
  ({ parts, }, pos)
}
