///|
/// FLV tag type identifier.
#derive(Eq, @debug.Debug)
pub(all) enum FlvTagKind {
  Audio
  Video
  Script
  Other(Int32)
}

///|
pub fn FlvTagKind::code(self : FlvTagKind) -> Int32 {
  match self {
    Audio => 8
    Video => 9
    Script => 18
    Other(n) => n
  }
}

///|
pub fn FlvTagKind::of(code : Int32) -> FlvTagKind {
  match code {
    8 => Audio
    9 => Video
    18 => Script
    n => Other(n)
  }
}

///|
/// One FLV tag record (header + payload).
#derive(Eq, @debug.Debug)
pub(all) struct FlvTag {
  kind : FlvTagKind
  timestamp : UInt32
  stream_id : Int32
  data : Bytes
}

///|
/// FLV file header (`"FLV"`, version 1, flags, data offset = 9).
#derive(Eq, @debug.Debug)
pub(all) struct FlvHeader {
  has_audio : Bool
  has_video : Bool
}

///|
pub fn FlvHeader::encode(self : FlvHeader) -> Bytes {
  let flags = (if self.has_audio { 0x04 } else { 0 }) |
    (if self.has_video { 0x01 } else { 0 })
  Bytes::from_array([
    b'F',
    b'L',
    b'V',
    b'\x01',
    flags.to_byte(),
    b'\x00',
    b'\x00',
    b'\x00',
    b'\x09',
    b'\x00',
    b'\x00',
    b'\x00',
    b'\x00',
  ])
}

///|
pub fn FlvHeader::parse(
  data : BytesView,
) -> (FlvHeader, Int32) raise @spec.MediaError {
  if data.length() < 9 {
    raise @spec.MediaError::Truncated(need=9, got=data.length())
  }
  if data[0] != b'F' || data[1] != b'L' || data[2] != b'V' {
    raise @spec.MediaError::Invalid(why="invalid FLV signature")
  }
  let flags = data[4].to_int()
  let offset = (data[5].to_int() << 24) |
    (data[6].to_int() << 16) |
    (data[7].to_int() << 8) |
    data[8].to_int()
  (
    { has_audio: (flags & 0x04) != 0, has_video: (flags & 0x01) != 0, },
    offset + 4,
  )
}

///|
/// Encode one FLV tag followed by its 4-byte `PreviousTagSize`.
pub fn FlvTag::encode(self : FlvTag) -> Bytes {
  let size = self.data.length()
  let out = @buffer.Buffer()
  out.write_byte((self.kind.code() & 0xFF).to_byte())
  out.write_byte(((size >> 16) & 0xFF).to_byte())
  out.write_byte(((size >> 8) & 0xFF).to_byte())
  out.write_byte((size & 0xFF).to_byte())
  out.write_byte(((self.timestamp >> 16) & 0xFFU).to_byte())
  out.write_byte(((self.timestamp >> 8) & 0xFFU).to_byte())
  out.write_byte((self.timestamp & 0xFFU).to_byte())
  out.write_byte(((self.timestamp >> 24) & 0xFFU).to_byte())
  out.write_bytesview(b"\x00\x00\x00")
  out.write_bytesview(self.data)
  let prev = size + 11
  out.write_byte(((prev >> 24) & 0xFF).to_byte())
  out.write_byte(((prev >> 16) & 0xFF).to_byte())
  out.write_byte(((prev >> 8) & 0xFF).to_byte())
  out.write_byte((prev & 0xFF).to_byte())
  out.contents()
}

///|
/// Parse one FLV tag at `offset`, returning `(tag, next_offset)`.
pub fn FlvTag::parse_at(
  data : BytesView,
  offset : Int32,
) -> (FlvTag, Int32) raise @spec.MediaError {
  if offset + 11 > data.length() {
    raise @spec.MediaError::Truncated(need=11, got=data.length() - offset)
  }
  let kind = FlvTagKind::of(data[offset].to_int())
  let size = (data[offset + 1].to_int() << 16) |
    (data[offset + 2].to_int() << 8) |
    data[offset + 3].to_int()
  let ts = (data[offset + 4].to_int().reinterpret_as_uint() << 16) |
    (data[offset + 5].to_int().reinterpret_as_uint() << 8) |
    data[offset + 6].to_int().reinterpret_as_uint() |
    (data[offset + 7].to_int().reinterpret_as_uint() << 24)
  let stream_id = (data[offset + 8].to_int() << 16) |
    (data[offset + 9].to_int() << 8) |
    data[offset + 10].to_int()
  let body_start = offset + 11
  if body_start + size > data.length() {
    raise @spec.MediaError::Truncated(need=size, got=data.length() - body_start)
  }
  let body = data[body_start:body_start + size].to_owned()
  let next = body_start + size + 4
  ({ kind, timestamp: ts, stream_id, data: body, }, next)
}

///|
/// Enhanced-RTMP v2 FourCC packet types.
#derive(Eq, @debug.Debug)
pub(all) enum ExPacketType {
  SequenceStart
  CodedFrames
  SequenceEnd
  CodedFramesX
  Metadata
  Mpeg2TsSequenceStart
  Multitrack
  Other(Int32)
}

///|
pub fn ExPacketType::code(self : ExPacketType) -> Int32 {
  match self {
    SequenceStart => 0
    CodedFrames => 1
    SequenceEnd => 2
    CodedFramesX => 3
    Metadata => 4
    Mpeg2TsSequenceStart => 5
    Multitrack => 6
    Other(n) => n
  }
}

///|
pub fn ExPacketType::of(code : Int32) -> ExPacketType {
  match code {
    0 => SequenceStart
    1 => CodedFrames
    2 => SequenceEnd
    3 => CodedFramesX
    4 => Metadata
    5 => Mpeg2TsSequenceStart
    6 => Multitrack
    n => Other(n)
  }
}

///|
/// Enhanced-RTMP v2 video header (`IsExHeader = 1`).
#derive(Eq, @debug.Debug)
pub(all) struct ExVideoHeader {
  frame_type : Int32
  packet_type : ExPacketType
  fourcc : String
  track_id : Int32?
  composition_time : Int32
  payload : Bytes
}

///|
pub fn fourcc_to_codec(fourcc : StringView) -> @spec.CodecId {
  if fourcc == "hvc1" {
    @spec.CodecId::H265
  } else if fourcc == "av01" {
    @spec.CodecId::Av1
  } else if fourcc == "vp09" {
    @spec.CodecId::Vp9
  } else if fourcc == "avc1" {
    @spec.CodecId::H264
  } else if fourcc == "Opus" {
    @spec.CodecId::Opus
  } else if fourcc == "fLaC" {
    @spec.CodecId::Flac
  } else if fourcc == "ac-3" {
    @spec.CodecId::Ac3
  } else if fourcc == "ec-3" {
    @spec.CodecId::Eac3
  } else if fourcc == "mp4a" {
    @spec.CodecId::Aac
  } else {
    @spec.CodecId::Custom(fourcc.to_owned())
  }
}

///|
pub fn ExVideoHeader::parse(
  data : BytesView,
) -> ExVideoHeader raise @spec.MediaError {
  if data.length() < 5 {
    raise @spec.MediaError::Truncated(need=5, got=data.length())
  }
  let b0 = data[0].to_int()
  if (b0 & 0x80) == 0 {
    raise @spec.MediaError::Invalid(why="not an Enhanced-RTMP v2 header")
  }
  let frame_type = (b0 >> 4) & 0x07
  let mut packet_type = ExPacketType::of(b0 & 0x0F)
  let mut pos = 1
  let mut track_id : Int32? = None
  if packet_type == Multitrack {
    if pos + 2 > data.length() {
      raise @spec.MediaError::Truncated(need=2, got=data.length() - pos)
    }
    packet_type = ExPacketType::of(data[pos].to_int() & 0x0F)
    track_id = Some(data[pos + 1].to_int())
    pos += 2
  }
  if pos + 4 > data.length() {
    raise @spec.MediaError::Truncated(need=4, got=data.length() - pos)
  }
  let sb = StringBuilder()
  for i in 0..<4 {
    sb.write_char(data[pos + i].to_int().unsafe_to_char())
  }
  let fourcc = sb.to_string()
  pos += 4
  let mut composition_time = 0
  if packet_type == CodedFrames && pos + 3 <= data.length() {
    let raw = (data[pos].to_int() << 16) |
      (data[pos + 1].to_int() << 8) |
      data[pos + 2].to_int()
    composition_time = if (raw & 0x800000) != 0 { raw - 0x1000000 } else { raw }
    pos += 3
  }
  {
    frame_type,
    packet_type,
    fourcc,
    track_id,
    composition_time,
    payload: data[pos:].to_owned(),
  }
}

///|
pub fn ExVideoHeader::encode(self : ExVideoHeader) -> Bytes {
  let out = @buffer.Buffer()
  match self.track_id {
    Some(tid) => {
      out.write_byte((0x80 | ((self.frame_type & 0x07) << 4) | 6).to_byte())
      out.write_byte((self.packet_type.code() & 0x0F).to_byte())
      out.write_byte((tid & 0xFF).to_byte())
    }
    None =>
      out.write_byte(
        (0x80 |
        ((self.frame_type & 0x07) << 4) |
        (self.packet_type.code() & 0x0F)).to_byte(),
      )
  }
  out.write_string_utf8(self.fourcc)
  if self.packet_type == CodedFrames {
    let c = self.composition_time & 0xFFFFFF
    out.write_byte(((c >> 16) & 0xFF).to_byte())
    out.write_byte(((c >> 8) & 0xFF).to_byte())
    out.write_byte((c & 0xFF).to_byte())
  }
  out.write_bytesview(self.payload)
  out.contents()
}

///|
/// Enhanced-RTMP v2 audio header (`SoundFormat = 9` / `ExHeader`).
#derive(Eq, @debug.Debug)
pub(all) struct ExAudioHeader {
  packet_type : ExPacketType
  fourcc : String
  payload : Bytes
}

///|
pub fn ExAudioHeader::parse(
  data : BytesView,
) -> ExAudioHeader raise @spec.MediaError {
  if data.length() < 5 {
    raise @spec.MediaError::Truncated(need=5, got=data.length())
  }
  let b0 = data[0].to_int()
  if ((b0 >> 4) & 0x0F) != 9 {
    raise @spec.MediaError::Invalid(why="not an Enhanced-RTMP v2 audio header")
  }
  let packet_type = ExPacketType::of(b0 & 0x0F)
  let sb = StringBuilder()
  for i in 1..<5 {
    sb.write_char(data[i].to_int().unsafe_to_char())
  }
  { packet_type, fourcc: sb.to_string(), payload: data[5:].to_owned(), }
}

///|
pub fn ExAudioHeader::encode(self : ExAudioHeader) -> Bytes {
  let out = @buffer.Buffer()
  out.write_byte((0x90 | (self.packet_type.code() & 0x0F)).to_byte())
  out.write_string_utf8(self.fourcc)
  out.write_bytesview(self.payload)
  out.contents()
}
