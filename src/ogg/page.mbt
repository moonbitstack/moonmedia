///|
/// RFC 3533 Ogg CRC-32 (polynomial `0x04C11DB7`, direct / non-reflected, init 0, xor 0).
pub fn crc32(data : BytesView) -> UInt32 {
  let mut crc = 0U
  for i in 0..<data.length() {
    crc = crc ^ (data[i].to_int().reinterpret_as_uint() << 24)
    for _ in 0..<8 {
      if (crc & 0x80000000U) != 0U {
        crc = (crc << 1) ^ 0x04C11DB7U
      } else {
        crc = crc << 1
      }
    }
  }
  crc
}

///|
/// RFC 3533 Ogg bitstream page.
#derive(Eq, @debug.Debug)
pub(all) struct OggPage {
  version : Int32
  continued : Bool
  bos : Bool
  eos : Bool
  granule_position : Int64
  serial : UInt32
  sequence : UInt32
  segments : Array[Int32]
  body : Bytes
}

///|
pub fn OggPage::new(
  serial : UInt32,
  sequence : UInt32,
  granule_position : Int64,
  body : Bytes,
  bos~ : Bool = false,
  eos~ : Bool = false,
  continued~ : Bool = false,
  segments~ : Array[Int32] = [],
) -> OggPage {
  let segs = if segments.length() > 0 {
    segments
  } else {
    let out : Array[Int32] = []
    let mut rem = body.length()
    while rem >= 255 {
      out.push(255)
      rem -= 255
    }
    out.push(rem)
    out
  }
  {
    version: 0,
    continued,
    bos,
    eos,
    granule_position,
    serial,
    sequence,
    segments: segs,
    body,
  }
}

///|
fn write_u32le(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}

///|
fn write_i64le(buf : @buffer.Buffer, v : Int64) -> Unit {
  let u = v.reinterpret_as_uint64()
  for i in 0..<8 {
    buf.write_byte(((u >> (i * 8)) & 0xFFUL).to_byte())
  }
}

///|
fn read_u32le(data : BytesView, at : Int32) -> UInt32 {
  data[at].to_int().reinterpret_as_uint() |
  (data[at + 1].to_int().reinterpret_as_uint() << 8) |
  (data[at + 2].to_int().reinterpret_as_uint() << 16) |
  (data[at + 3].to_int().reinterpret_as_uint() << 24)
}

///|
fn read_i64le(data : BytesView, at : Int32) -> Int64 {
  let mut u = 0UL
  for i in 0..<8 {
    u = u | (data[at + i].to_int().to_uint64() << (i * 8))
  }
  u.reinterpret_as_int64()
}

///|
pub fn OggPage::encode(self : OggPage) -> Bytes {
  let buf = @buffer.Buffer()
  buf.write_bytesview(b"OggS")
  buf.write_byte((self.version & 0xFF).to_byte())
  let flags = (if self.continued { 0x01 } else { 0 }) |
    (if self.bos { 0x02 } else { 0 }) |
    (if self.eos { 0x04 } else { 0 })
  buf.write_byte(flags.to_byte())
  write_i64le(buf, self.granule_position)
  write_u32le(buf, self.serial)
  write_u32le(buf, self.sequence)
  buf.write_bytesview(b"\x00\x00\x00\x00") // CRC placeholder at bytes 22..25
  buf.write_byte((self.segments.length() & 0xFF).to_byte())
  for s in self.segments {
    buf.write_byte((s & 0xFF).to_byte())
  }
  buf.write_bytesview(self.body)
  let raw = buf.contents().to_array()
  let c = crc32(Bytes::from_array(raw)[:])
  raw[22] = (c & 0xFFU).to_byte()
  raw[23] = ((c >> 8) & 0xFFU).to_byte()
  raw[24] = ((c >> 16) & 0xFFU).to_byte()
  raw[25] = ((c >> 24) & 0xFFU).to_byte()
  Bytes::from_array(raw)
}

///|
/// Parse one Ogg page starting at `offset`, verifying its CRC-32.
/// Returns `(page, next_offset)`.
pub fn OggPage::parse_at(
  data : BytesView,
  offset : Int32,
) -> (OggPage, Int32) raise @spec.MediaError {
  if offset + 27 > data.length() {
    raise @spec.MediaError::Truncated(need=27, got=data.length() - offset)
  }
  if data[offset] != b'O' ||
    data[offset + 1] != b'g' ||
    data[offset + 2] != b'g' ||
    data[offset + 3] != b'S' {
    raise @spec.MediaError::Invalid(why="missing OggS capture pattern")
  }
  let version = data[offset + 4].to_int()
  let flags = data[offset + 5].to_int()
  let granule_position = read_i64le(data, offset + 6)
  let serial = read_u32le(data, offset + 14)
  let sequence = read_u32le(data, offset + 18)
  let expected_crc = read_u32le(data, offset + 22)
  let num_segs = data[offset + 26].to_int()
  let body_start = offset + 27 + num_segs
  if body_start > data.length() {
    raise @spec.MediaError::Truncated(
      need=27 + num_segs,
      got=data.length() - offset,
    )
  }
  let segments : Array[Int32] = []
  let mut body_len = 0
  for i in 0..<num_segs {
    let s = data[offset + 27 + i].to_int()
    segments.push(s)
    body_len += s
  }
  let end = body_start + body_len
  if end > data.length() {
    raise @spec.MediaError::Truncated(
      need=body_len,
      got=data.length() - body_start,
    )
  }
  // Verify CRC with bytes 22..25 zeroed
  let copy = data[offset:end].to_owned().to_array()
  copy[22] = b'\x00'
  copy[23] = b'\x00'
  copy[24] = b'\x00'
  copy[25] = b'\x00'
  let got_crc = crc32(Bytes::from_array(copy)[:])
  if got_crc != expected_crc {
    raise @spec.MediaError::Checksum(expected=expected_crc, got=got_crc)
  }
  let body = data[body_start:end].to_owned()
  (
    {
      version,
      continued: (flags & 0x01) != 0,
      bos: (flags & 0x02) != 0,
      eos: (flags & 0x04) != 0,
      granule_position,
      serial,
      sequence,
      segments,
      body,
    },
    end,
  )
}
