///|
/// A segment index, `sidx` (ISO/IEC 14496-12 §8.16.3).
///
/// It says where the pieces of a fragmented stream are, in a form a player can
/// read without downloading them, which is how a DASH client knows what to
/// fetch next.
#derive(Eq, @debug.Debug)
pub(all) struct SegmentIndex {
  reference_id : Int32
  timescale : Int64
  earliest_presentation_time : Int64
  first_offset : Int64
  references : Array[IndexReference]
}

///|
/// One piece of a segment index: how big the next piece is and how long it
/// plays, or a pointer to another index.
#derive(Eq, @debug.Debug)
pub(all) struct IndexReference {
  /// Whether this points at another index rather than at media.
  reference_type : Bool
  /// How many bytes the piece takes, or how large the index it points at is.
  referenced_size : Int64
  subsegment_duration : Int64
  starts_with_sap : Bool
  sap_type : Int32
  sap_delta_time : Int64
}

///|
/// Read a `sidx` box.
pub fn segment_index(box : Box) -> SegmentIndex raise Mp4Error {
  let raw = box.raw()[:]
  let version = read_u8(raw, 0)
  let reference_id = read_u32(raw, 4)
  let mut at = 8
  // Between the last field and the count there are two reserved bytes, which is
  // where a reader that counted from the wrong end of the box goes wrong.
  let (timescale, earliest, first_offset) = if version == 0 {
    let timescale = read_u32(raw, 8).to_int64()
    let earliest = read_u32(raw, 12).to_int64()
    at = 22
    (timescale, earliest, read_u32(raw, 16).to_int64())
  } else {
    let timescale = read_u32(raw, 8).to_int64()
    let earliest = read_u64(raw, 12)
    at = 30
    (timescale, earliest, read_u64(raw, 20))
  }
  let count = read_u16(raw, at)
  at = at + 2
  let references : Array[IndexReference] = []
  for i = 0; i < count; i = i + 1 {
    let word = read_u32(raw, at + i * 12)
    let duration = read_u32(raw, at + i * 12 + 4).to_int64()
    let sap = read_u32(raw, at + i * 12 + 8)
    references.push({
      reference_type: (word & 0x8000_0000) != 0,
      referenced_size: (word & 0x7FFF_FFFF).to_int64(),
      subsegment_duration: duration,
      starts_with_sap: (sap & 0x8000_0000) != 0,
      sap_type: (sap >> 28) & 0x7,
      sap_delta_time: (sap & 0x0FFF_FFFF).to_int64(),
    })
  }
  {
    reference_id,
    timescale,
    earliest_presentation_time: earliest,
    first_offset,
    references,
  }
}

///|
/// Write a segment index back as a `sidx` box.
///
/// The version is chosen from the values: a presentation time or an offset past
/// what 32 bits hold needs the wide form, and a reader that assumed the narrow
/// one would run into the next field.
pub fn SegmentIndex::encode(self : SegmentIndex) -> Bytes {
  let wide = self.earliest_presentation_time > 0xFFFF_FFFFL ||
    self.first_offset > 0xFFFF_FFFFL
  let buf = @buffer.Buffer()
  buf.write_byte(if wide { b'\x01' } else { b'\x00' })
  buf.write_byte(b'\x00')
  buf.write_byte(b'\x00')
  buf.write_byte(b'\x00')
  write_u32(buf, self.reference_id)
  write_u32(buf, self.timescale.to_int())
  if wide {
    write_u64(buf, self.earliest_presentation_time)
    write_u64(buf, self.first_offset)
  } else {
    write_u32(buf, self.earliest_presentation_time.to_int())
    write_u32(buf, self.first_offset.to_int())
  }
  // Two reserved bytes, then the count of references.
  buf.write_byte(b'\x00')
  buf.write_byte(b'\x00')
  buf.write_byte(((self.references.length() >> 8) & 0xFF).to_byte())
  buf.write_byte((self.references.length() & 0xFF).to_byte())
  for reference in self.references {
    let kind = if reference.reference_type { 0x8000_0000 } else { 0 }
    write_u32(buf, kind | (reference.referenced_size.to_int() & 0x7FFF_FFFF))
    write_u32(buf, reference.subsegment_duration.to_int())
    let sap = (if reference.starts_with_sap { 0x8000_0000 } else { 0 }) |
      ((reference.sap_type & 0x7) << 28) |
      (reference.sap_delta_time.to_int() & 0x0FFF_FFFF)
    write_u32(buf, sap)
  }
  Box::bytes("sidx", buf.contents()).encode()
}

///|
/// ISO/IEC 23009-1 / CMAF `emsg` (Event Message Box, version 0 and 1).
#derive(Eq, @debug.Debug)
pub(all) struct Emsg {
  version : Int32
  scheme_id_uri : String
  value : String
  timescale : UInt32
  presentation_time : UInt64
  presentation_time_delta : UInt32
  event_duration : UInt32
  id : UInt32
  message_data : Bytes
}

///|
fn read_cstr(data : BytesView, at : Int32) -> (String, Int32) {
  let mut end = at
  while end < data.length() && data[end] != b'\x00' {
    end += 1
  }
  let s = @utf8.decode_lossy(data[at:end])
  (s, if end < data.length() { end + 1 } else { end })
}

///|
pub fn Emsg::parse(b : Box) -> Emsg raise Mp4Error {
  let p = b.raw()[:]
  if p.length() < 4 {
    raise Malformed(at=0, want="4-byte emsg header", got=p.length().to_string())
  }
  let version = p[0].to_int()
  if version == 1 {
    let timescale = be_u32(p, 4)
    let presentation_time = be_u64(p, 8)
    let event_duration = be_u32(p, 16)
    let id = be_u32(p, 20)
    let (scheme_id_uri, pos1) = read_cstr(p, 24)
    let (value, pos2) = read_cstr(p, pos1)
    {
      version,
      scheme_id_uri,
      value,
      timescale,
      presentation_time,
      presentation_time_delta: 0U,
      event_duration,
      id,
      message_data: p[pos2:].to_owned(),
    }
  } else {
    let (scheme_id_uri, pos1) = read_cstr(p, 4)
    let (value, pos2) = read_cstr(p, pos1)
    let timescale = be_u32(p, pos2)
    let presentation_time_delta = be_u32(p, pos2 + 4)
    let event_duration = be_u32(p, pos2 + 8)
    let id = be_u32(p, pos2 + 12)
    {
      version: 0,
      scheme_id_uri,
      value,
      timescale,
      presentation_time: 0UL,
      presentation_time_delta,
      event_duration,
      id,
      message_data: p[pos2 + 16:].to_owned(),
    }
  }
}

///|
pub fn Emsg::encode(self : Emsg) -> Bytes {
  let body = @buffer.Buffer()
  body.write_byte((self.version & 0xFF).to_byte())
  body.write_bytesview(b"\x00\x00\x00")
  if self.version == 1 {
    put_be32(body, self.timescale)
    put_be64(body, self.presentation_time)
    put_be32(body, self.event_duration)
    put_be32(body, self.id)
    body.write_string_utf8(self.scheme_id_uri)
    body.write_byte(b'\x00')
    body.write_string_utf8(self.value)
    body.write_byte(b'\x00')
  } else {
    body.write_string_utf8(self.scheme_id_uri)
    body.write_byte(b'\x00')
    body.write_string_utf8(self.value)
    body.write_byte(b'\x00')
    put_be32(body, self.timescale)
    put_be32(body, self.presentation_time_delta)
    put_be32(body, self.event_duration)
    put_be32(body, self.id)
  }
  body.write_bytesview(self.message_data)
  Box::bytes("emsg", body.contents()).encode()
}

///|
/// ISO/IEC 14496-12 `prft` (Producer Reference Time Box).
#derive(Eq, @debug.Debug)
pub(all) struct Prft {
  reference_track_id : UInt32
  ntp_timestamp : UInt64
  media_time : UInt64
}

///|
pub fn Prft::parse(b : Box) -> Prft raise Mp4Error {
  let p = b.raw()[:]
  if p.length() < 20 {
    raise Malformed(
      at=0,
      want="20-byte prft header",
      got=p.length().to_string(),
    )
  }
  let version = p[0].to_int()
  let reference_track_id = be_u32(p, 4)
  let ntp_timestamp = be_u64(p, 8)
  let media_time = if version == 1 {
    be_u64(p, 16)
  } else {
    be_u32(p, 16).to_uint64()
  }
  { reference_track_id, ntp_timestamp, media_time, }
}

///|
pub fn Prft::encode(self : Prft) -> Bytes {
  let body = @buffer.Buffer()
  body.write_bytesview(b"\x01\x00\x00\x00")
  put_be32(body, self.reference_track_id)
  put_be64(body, self.ntp_timestamp)
  put_be64(body, self.media_time)
  Box::bytes("prft", body.contents()).encode()
}

///|
/// Entry in a `tfra` (Track Fragment Random Access Box).
#derive(Eq, @debug.Debug)
pub(all) struct TfraEntry {
  time : UInt64
  moof_offset : UInt64
  traf_number : Int32
  trun_number : Int32
  sample_number : Int32
}

///|
/// ISO/IEC 14496-12 `tfra` box.
#derive(Eq, @debug.Debug)
pub(all) struct Tfra {
  track_id : UInt32
  entries : Array[TfraEntry]
}

///|
pub fn Tfra::encode(self : Tfra) -> Bytes {
  let body = @buffer.Buffer()
  body.write_bytesview(b"\x01\x00\x00\x00")
  put_be32(body, self.track_id)
  put_be32(body, 0U)
  put_be32(body, self.entries.length().reinterpret_as_uint())
  for e in self.entries {
    put_be64(body, e.time)
    put_be64(body, e.moof_offset)
    body.write_byte((e.traf_number & 0xFF).to_byte())
    body.write_byte((e.trun_number & 0xFF).to_byte())
    body.write_byte((e.sample_number & 0xFF).to_byte())
  }
  Box::bytes("tfra", body.contents()).encode()
}

///|
/// Build an `mfra` (Movie Fragment Random Access Box) containing `tfra` + `mfro`.
pub fn encode_mfra(tfras : Array[Tfra]) -> Bytes {
  let inner = @buffer.Buffer()
  for t in tfras {
    inner.write_bytesview(t.encode())
  }
  let total_size = 8 + inner.contents().length() + 16
  let mfro = @buffer.Buffer()
  mfro.write_bytesview(b"\x00\x00\x00\x00")
  put_be32(mfro, total_size.reinterpret_as_uint())
  inner.write_bytesview(Box::bytes("mfro", mfro.contents()).encode())
  Box::bytes("mfra", inner.contents()).encode()
}
