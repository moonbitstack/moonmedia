///|
/// RFC 8794 EBML variable-size integer (`VINT`) decoding and encoding.
#derive(Eq, @debug.Debug)
pub(all) struct Vint {
  value : UInt64
  width : Int32
  unknown : Bool
}

///|
/// Decode an EBML element ID (keeps the leading marker bit) at `offset`.
pub fn read_id(
  data : BytesView,
  offset : Int32,
) -> (UInt64, Int32) raise @spec.MediaError {
  if offset >= data.length() {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let first = data[offset].to_int()
  if first == 0 {
    raise @spec.MediaError::Invalid(why="invalid EBML VINT id byte 0x00")
  }
  let mut mask = 0x80
  let mut width = 1
  while (first & mask) == 0 && width <= 8 {
    mask = mask >> 1
    width += 1
  }
  if width > 4 || offset + width > data.length() {
    raise @spec.MediaError::Truncated(need=width, got=data.length() - offset)
  }
  let mut v = first.to_uint64()
  for i in 1..<width {
    v = (v << 8) | data[offset + i].to_int().to_uint64()
  }
  (v, width)
}

///|
/// Decode an EBML data-size VINT (strips leading marker bit) at `offset`.
pub fn read_size(
  data : BytesView,
  offset : Int32,
) -> Vint raise @spec.MediaError {
  if offset >= data.length() {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let first = data[offset].to_int()
  if first == 0 {
    raise @spec.MediaError::Invalid(why="invalid EBML VINT size byte 0x00")
  }
  let mut mask = 0x80
  let mut width = 1
  while (first & mask) == 0 && width <= 8 {
    mask = mask >> 1
    width += 1
  }
  if width > 8 || offset + width > data.length() {
    raise @spec.MediaError::Truncated(need=width, got=data.length() - offset)
  }
  let mut v = (first & (mask - 1)).to_uint64()
  let mut all_ones = (first & (mask - 1)) == mask - 1
  for i in 1..<width {
    let b = data[offset + i].to_int()
    v = (v << 8) | b.to_uint64()
    if b != 0xFF {
      all_ones = false
    }
  }
  { value: v, width, unknown: all_ones, }
}

///|
/// Encode an EBML element ID (1–4 bytes).
pub fn write_id(buf : @buffer.Buffer, id : UInt64) -> Unit {
  if id <= 0xFFUL {
    buf.write_byte((id & 0xFFUL).to_byte())
  } else if id <= 0xFFFFUL {
    buf.write_byte(((id >> 8) & 0xFFUL).to_byte())
    buf.write_byte((id & 0xFFUL).to_byte())
  } else if id <= 0xFFFFFFUL {
    buf.write_byte(((id >> 16) & 0xFFUL).to_byte())
    buf.write_byte(((id >> 8) & 0xFFUL).to_byte())
    buf.write_byte((id & 0xFFUL).to_byte())
  } else {
    buf.write_byte(((id >> 24) & 0xFFUL).to_byte())
    buf.write_byte(((id >> 16) & 0xFFUL).to_byte())
    buf.write_byte(((id >> 8) & 0xFFUL).to_byte())
    buf.write_byte((id & 0xFFUL).to_byte())
  }
}

///|
/// Encode an EBML data-size VINT using minimal width (1–8 bytes).
pub fn write_size(buf : @buffer.Buffer, size : UInt64) -> Unit {
  let mut width = 1
  while width < 8 && size >= (1UL << (width * 7)) - 1UL {
    width += 1
  }
  let marker = 1 << (8 - width)
  for i in 0..<width {
    let shift = (width - 1 - i) * 8
    let mut b = ((size >> shift) & 0xFFUL).to_int()
    if i == 0 {
      b = b | marker
    }
    buf.write_byte(b.to_byte())
  }
}

///|
/// Encode an EBML unknown-length size marker (`0x01FFFFFFFFFFFFFF`).
pub fn write_unknown_size(buf : @buffer.Buffer) -> Unit {
  buf.write_bytesview(b"\x01\xFF\xFF\xFF\xFF\xFF\xFF\xFF")
}

///|
/// Decode an unsigned big-endian integer from an EBML element payload.
pub fn read_uint(data : BytesView) -> UInt64 {
  let mut v = 0UL
  for i in 0..<data.length() {
    v = (v << 8) | data[i].to_int().to_uint64()
  }
  v
}

///|
/// Encode an unsigned big-endian integer (minimum 1 byte).
pub fn write_uint(buf : @buffer.Buffer, v : UInt64) -> Unit {
  if v == 0UL {
    buf.write_byte(b'\x00')
    return
  }
  let bytes : Array[Byte] = []
  let mut n = v
  while n > 0UL {
    bytes.push((n & 0xFFUL).to_byte())
    n = n >> 8
  }
  for i in 0..<bytes.length() {
    buf.write_byte(bytes[bytes.length() - 1 - i])
  }
}

///|
/// Write a complete EBML element (`id + size + payload`).
pub fn write_elem(buf : @buffer.Buffer, id : UInt64, payload : Bytes) -> Unit {
  write_id(buf, id)
  write_size(buf, payload.length().to_uint64())
  buf.write_bytesview(payload)
}
