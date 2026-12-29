///|
/// RFC 7845 `OpusTags` comment header.
#derive(Eq, @debug.Debug)
pub(all) struct OpusTags {
  vendor : String
  comments : Array[String]
}

///|
pub fn OpusTags::encode(self : OpusTags) -> Bytes {
  let buf = @buffer.Buffer()
  buf.write_bytesview(b"OpusTags")
  let vb = @utf8.encode(self.vendor[:])
  write_u32le(buf, vb.length().reinterpret_as_uint())
  buf.write_bytesview(vb)
  write_u32le(buf, self.comments.length().reinterpret_as_uint())
  for c in self.comments {
    let cb = @utf8.encode(c[:])
    write_u32le(buf, cb.length().reinterpret_as_uint())
    buf.write_bytesview(cb)
  }
  buf.contents()
}

///|
pub fn OpusTags::parse(data : BytesView) -> OpusTags raise @spec.MediaError {
  if data.length() < 16 || data[0:8].to_owned() != b"OpusTags" {
    raise @spec.MediaError::Invalid(why="invalid OpusTags header")
  }
  let vlen = read_u32le(data, 8).reinterpret_as_int()
  let mut pos = 12
  if pos + vlen + 4 > data.length() {
    raise @spec.MediaError::Truncated(need=vlen + 4, got=data.length() - pos)
  }
  let vendor = @utf8.decode_lossy(data[pos:pos + vlen])
  pos += vlen
  let count = read_u32le(data, pos).reinterpret_as_int()
  pos += 4
  let comments : Array[String] = []
  for _ in 0..<count {
    if pos + 4 > data.length() {
      raise @spec.MediaError::Truncated(need=4, got=data.length() - pos)
    }
    let clen = read_u32le(data, pos).reinterpret_as_int()
    pos += 4
    if pos + clen > data.length() {
      raise @spec.MediaError::Truncated(need=clen, got=data.length() - pos)
    }
    comments.push(@utf8.decode_lossy(data[pos:pos + clen]))
    pos += clen
  }
  { vendor, comments, }
}

///|
/// Streaming Ogg demuxer implementing `@spec.Demuxer`.
/// Reassembles logical packets spanning multiple 255-byte segments and pages.
pub struct OggDemuxer {
  mut buf : Array[Byte]
  track_list : Array[@spec.TrackInfo]
  pending : Map[UInt32, Array[Byte]]
}

///|
pub fn OggDemuxer::new() -> OggDemuxer {
  { buf: [], track_list: [], pending: {}, }
}

///|
pub impl @spec.Demuxer for OggDemuxer with fn tracks(self) {
  self.track_list
}

///|
pub impl @spec.Demuxer for OggDemuxer with fn push(self, chunk) {
  for i in 0..<chunk.length() {
    self.buf.push(chunk[i])
  }
  let view = Bytes::from_array(self.buf)[:]
  let events : Array[@spec.DemuxEvent] = []
  let mut pos = 0
  while pos < view.length() {
    let (page, next) = OggPage::parse_at(view, pos) catch {
      @spec.MediaError::Truncated(..) => break
      e => raise e
    }
    pos = next
    if page.bos {
      let codec = if page.body.length() >= 8 &&
        page.body[0:8].to_owned() == b"OpusHead" {
        @spec.CodecId::Opus
      } else if page.body.length() >= 5 &&
        page.body[0:5].to_owned() == b"\x7FFLAC" {
        @spec.CodecId::Flac
      } else {
        @spec.CodecId::Custom("ogg")
      }
      let info = @spec.TrackInfo::new(
        page.serial.reinterpret_as_int(),
        @spec.TrackKind::Audio,
        codec,
        @spec.TimeBase::hz(48000L),
        extra=page.body,
      )
      self.track_list.push(info)
      events.push(@spec.DemuxEvent::Track(info))
    }
    let acc = match self.pending.get(page.serial) {
      Some(a) => a
      None => {
        let a : Array[Byte] = []
        self.pending[page.serial] = a
        a
      }
    }
    let mut bpos = 0
    for seg in page.segments {
      for j in 0..<seg {
        acc.push(page.body[bpos + j])
      }
      bpos += seg
      if seg < 255 {
        let pkt = @spec.MediaPacket::new(
          page.serial.reinterpret_as_int(),
          page.granule_position,
          page.granule_position,
          0L,
          true,
          Bytes::from_array(acc),
        )
        events.push(@spec.DemuxEvent::Packet(pkt))
        acc.clear()
      }
    }
  }
  if pos > 0 {
    let rest : Array[Byte] = []
    for i in pos..<self.buf.length() {
      rest.push(self.buf[i])
    }
    self.buf = rest
  }
  events
}

///|
pub impl @spec.Demuxer for OggDemuxer with fn finish(_self) {
  [@spec.DemuxEvent::EndOfStream]
}

///|
/// Streaming Ogg muxer implementing `@spec.Muxer` with automatic cross-page
/// 255-byte lacing for large packets (> 64 KiB).
pub struct OggMuxer {
  mut serial : UInt32
  mut seq : UInt32
  tracks : Array[@spec.TrackInfo]
}

///|
pub fn OggMuxer::new(serial~ : UInt32 = 1U) -> OggMuxer {
  { serial, seq: 0U, tracks: [], }
}

///|
pub impl @spec.Muxer for OggMuxer with fn add_track(self, info) {
  let s = if info.id > 0 { info.id.reinterpret_as_uint() } else { self.serial }
  self.serial = s
  self.tracks.push(info)
  s.reinterpret_as_int()
}

///|
pub impl @spec.Muxer for OggMuxer with fn write_header(self) {
  if self.tracks.length() == 0 {
    return Bytes::make(0, 0)
  }
  let t = self.tracks[0]
  let bos = OggPage::new(
    self.serial,
    self.seq,
    0L,
    if t.extra.length() > 0 {
      t.extra
    } else {
      b"OpusHead\x01\x02\x38\x01\x80\xBB\x00\x00\x00\x00\x00"
    },
    bos=true,
  )
  self.seq += 1U
  bos.encode()
}

///|
pub impl @spec.Muxer for OggMuxer with fn write_packet(self, pkt) {
  let out = @buffer.Buffer()
  let max_page = 65025 // 255 * 255 bytes
  let mut pos = 0
  let mut continued = false
  while pos < pkt.data.length() || !continued {
    let rem = pkt.data.length() - pos
    let take = if rem > max_page { max_page } else { rem }
    let segs : Array[Int32] = []
    let mut left = take
    while left >= 255 {
      segs.push(255)
      left -= 255
    }
    if take < rem {
      // Continues onto next page — omit terminating <255 segment
    } else {
      segs.push(left)
    }
    let page = OggPage::new(
      pkt.track_id.reinterpret_as_uint(),
      self.seq,
      pkt.pts,
      pkt.data[pos:pos + take].to_owned(),
      continued~,
      segments=segs,
    )
    self.seq += 1U
    out.write_bytesview(page.encode())
    pos += take
    continued = true
    if take == rem {
      break
    }
  }
  out.contents()
}

///|
pub impl @spec.Muxer for OggMuxer with fn finish(_self) {
  Bytes::make(0, 0)
}
