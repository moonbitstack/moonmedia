///|
/// Matroska / WebM demuxer implementing `@spec.Demuxer` and supporting
/// `@moonvar/slice.ByteSource` 64-bit random access.
pub struct MkvDemuxer {
  mut timestamp_scale : Int64
  mut cluster_time : Int64
  track_list : Array[@spec.TrackInfo]
  mut buf : Array[Byte]
}

///|
pub fn MkvDemuxer::new() -> MkvDemuxer {
  {
    timestamp_scale: 1000000L, // 1 ms default
    cluster_time: 0L,
    track_list: [],
    buf: [],
  }
}

///|
/// Open a Matroska/WebM `ByteSource` and read its header elements.
pub fn MkvDemuxer::open(
  source : &@slice.ByteSource,
  max_probe~ : Int32 = 65536,
) -> (MkvDemuxer, Array[@spec.DemuxEvent]) raise @spec.MediaError {
  let len = source.length()
  let n = if len < max_probe.to_int64() { len.to_int() } else { max_probe }
  let bytes = @slice.read_bytes_at(source, 0L, n) catch {
    _ => raise @spec.MediaError::Truncated(need=n, got=0)
  }
  let d = MkvDemuxer::new()
  let events = @spec.Demuxer::push(d, bytes[:])
  (d, events)
}

///|
fn MkvDemuxer::parse_track_entry(
  self : MkvDemuxer,
  data : BytesView,
  events : Array[@spec.DemuxEvent],
) -> Unit raise @spec.MediaError {
  let mut pos = 0
  let mut id = 0
  let mut kind = @spec.TrackKind::Data
  let mut codec = @spec.CodecId::Custom("unknown")
  let mut width = 0
  let mut height = 0
  let mut channels = 0
  let mut extra = Bytes::make(0, 0)
  while pos < data.length() {
    let (eid, idw) = read_id(data, pos)
    pos += idw
    let sz = read_size(data, pos)
    pos += sz.width
    let end = if sz.unknown { data.length() } else { pos + sz.value.to_int() }
    if end > data.length() {
      break
    }
    let body = data[pos:end]
    if eid == id_track_number {
      id = read_uint(body).to_int()
    } else if eid == id_track_type {
      let t = read_uint(body).to_int()
      kind = match t {
        1 => @spec.TrackKind::Video
        2 => @spec.TrackKind::Audio
        17 => @spec.TrackKind::Subtitle
        _ => @spec.TrackKind::Data
      }
    } else if eid == id_codec_id {
      codec = matroska_codec(@utf8.decode_lossy(body)[:])
    } else if eid == id_codec_private {
      extra = body.to_owned()
    } else if eid == id_video {
      let mut vp = 0
      while vp < body.length() {
        let (veid, vidw) = read_id(body, vp)
        vp += vidw
        let vsz = read_size(body, vp)
        vp += vsz.width
        let vend = vp + vsz.value.to_int()
        if vend > body.length() {
          break
        }
        if veid == id_pixel_width {
          width = read_uint(body[vp:vend]).to_int()
        } else if veid == id_pixel_height {
          height = read_uint(body[vp:vend]).to_int()
        }
        vp = vend
      }
    } else if eid == id_audio {
      let mut ap = 0
      while ap < body.length() {
        let (aeid, aidw) = read_id(body, ap)
        ap += aidw
        let asz = read_size(body, ap)
        ap += asz.width
        let aend = ap + asz.value.to_int()
        if aend > body.length() {
          break
        }
        if aeid == id_channels {
          channels = read_uint(body[ap:aend]).to_int()
        }
        ap = aend
      }
    }
    pos = end
  }
  let tb : @spec.TimeBase = { num: self.timestamp_scale, den: 1000000000L, }
  let info = @spec.TrackInfo::new(
    id,
    kind,
    codec,
    tb,
    width~,
    height~,
    channels~,
    extra~,
  )
  self.track_list.push(info)
  events.push(@spec.DemuxEvent::Track(info))
}

///|
fn MkvDemuxer::parse_block(
  self : MkvDemuxer,
  data : BytesView,
  is_simple : Bool,
  events : Array[@spec.DemuxEvent],
) -> Unit raise @spec.MediaError {
  if data.length() < 4 {
    return
  }
  let tv = read_size(data, 0)
  let track_id = tv.value.to_int()
  let mut pos = tv.width
  let rel_hi = data[pos].to_int()
  let rel_lo = data[pos + 1].to_int()
  let raw_rel = (rel_hi << 8) | rel_lo
  let rel = if (raw_rel & 0x8000) != 0 { raw_rel - 0x10000 } else { raw_rel }
  let flags = data[pos + 2].to_int()
  pos += 3
  let sync = if is_simple { (flags & 0x80) != 0 } else { true }
  let lacing = (flags >> 1) & 0x03
  let frames = split_lacing(data[pos:], lacing)
  let pts = self.cluster_time + rel.to_int64()
  for f in frames {
    events.push(
      @spec.DemuxEvent::Packet(
        @spec.MediaPacket::new(track_id, pts, pts, 0L, sync, f),
      ),
    )
  }
}

///|
fn MkvDemuxer::scan(
  self : MkvDemuxer,
  data : BytesView,
  events : Array[@spec.DemuxEvent],
) -> Int32 raise @spec.MediaError {
  let mut pos = 0
  while pos < data.length() {
    let start = pos
    let (eid, idw) = read_id(data, pos) catch { _ => return start }
    pos += idw
    let sz = read_size(data, pos) catch { _ => return start }
    pos += sz.width
    if eid == id_segment || eid == id_cluster {
      // Descend directly into container (supports unknown-size live streaming!)
      continue
    }
    if sz.unknown {
      continue
    }
    let body_len = sz.value.to_int()
    if pos + body_len > data.length() {
      return start
    }
    let body = data[pos:pos + body_len]
    if eid == id_info || eid == id_tracks || eid == id_block_group {
      let _ = self.scan(body, events)
    } else if eid == id_timestamp_scale {
      self.timestamp_scale = read_uint(body).reinterpret_as_int64()
    } else if eid == id_track_entry {
      self.parse_track_entry(body, events)
    } else if eid == id_timestamp {
      self.cluster_time = read_uint(body).reinterpret_as_int64()
    } else if eid == id_simple_block {
      self.parse_block(body, true, events)
    } else if eid == id_block {
      self.parse_block(body, false, events)
    }
    pos += body_len
  }
  pos
}

///|
pub impl @spec.Demuxer for MkvDemuxer with fn tracks(self) {
  self.track_list
}

///|
pub impl @spec.Demuxer for MkvDemuxer with fn push(self, chunk) {
  for i in 0..<chunk.length() {
    self.buf.push(chunk[i])
  }
  let view = Bytes::from_array(self.buf)[:]
  let events : Array[@spec.DemuxEvent] = []
  let consumed = self.scan(view, events)
  if consumed > 0 {
    let rest : Array[Byte] = []
    for i in consumed..<self.buf.length() {
      rest.push(self.buf[i])
    }
    self.buf = rest
  }
  events
}

///|
pub impl @spec.Demuxer for MkvDemuxer with fn finish(_self) {
  [@spec.DemuxEvent::EndOfStream]
}
