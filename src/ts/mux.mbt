///|
/// Incremental MPEG-TS muxer implementing `@spec.Muxer`.
pub struct TsMuxer {
  streams : Array[Stream]
  counters : Map[Int32, Int32]
}

///|
pub fn TsMuxer::new() -> TsMuxer {
  { streams: [], counters: {}, }
}

///|
fn TsMuxer::next_cc(self : TsMuxer, pid : Int32) -> Int32 {
  let c = self.counters.get(pid).unwrap_or(0)
  self.counters[pid] = (c + 1) & 0x0F
  c
}

///|
pub impl @spec.Muxer for TsMuxer with fn add_track(self, info) {
  let pid = if info.id > 0 && info.id < 0x1FFF {
    info.id
  } else {
    0x100 + self.streams.length()
  }
  self.streams.push(Stream::new(codec_to_stream_type(info.codec), pid))
  pid
}

///|
pub impl @spec.Muxer for TsMuxer with fn write_header(self) {
  let pat = Pat::new(programs=[Program::new(1, 0x1000)])
  let pcr_pid = if self.streams.length() > 0 {
    self.streams[0].pid
  } else {
    0x100
  }
  let pmt = Pmt::new(program=1, pcr_pid~, streams=self.streams)
  let out = @buffer.Buffer()
  for p in pat.section().packets(0, counter=self.next_cc(0)) {
    out.write_bytesview(p.encode())
  }
  for p in pmt.section().packets(0x1000, counter=self.next_cc(0x1000)) {
    out.write_bytesview(p.encode())
  }
  out.contents()
}

///|
pub impl @spec.Muxer for TsMuxer with fn write_packet(self, pkt) {
  let raw = Pes::new(0xE0, pkt.data, pts=pkt.pts, dts=pkt.dts).encode()
  let out = @buffer.Buffer()
  let mut pos = 0
  let mut first = true
  while pos < raw.length() {
    let take = if raw.length() - pos > 184 { 184 } else { raw.length() - pos }
    let chunk = raw[pos:pos + take].to_owned()
    let p = Packet::new(
      pkt.track_id,
      chunk,
      counter=self.next_cc(pkt.track_id),
      starts_unit=first,
    )
    out.write_bytesview(p.encode())
    pos += take
    first = false
  }
  out.contents()
}

///|
pub impl @spec.Muxer for TsMuxer with fn finish(_self) {
  Bytes::make(0, 0)
}

///|
fn stream_type_to_codec(st : Int32) -> @spec.CodecId {
  match st {
    0x1B => @spec.CodecId::H264
    0x24 => @spec.CodecId::H265
    0x0F => @spec.CodecId::Aac
    0x03 | 0x04 => @spec.CodecId::Mp3
    0x81 => @spec.CodecId::Ac3
    0x87 => @spec.CodecId::Eac3
    0x86 => @spec.CodecId::Scte35
    _ => @spec.CodecId::Custom("ts-\{st}")
  }
}

///|
fn codec_to_stream_type(codec : @spec.CodecId) -> Int32 {
  match codec {
    @spec.CodecId::H264 => 0x1B
    @spec.CodecId::H265 => 0x24
    @spec.CodecId::Aac => 0x0F
    @spec.CodecId::Mp3 => 0x03
    @spec.CodecId::Ac3 => 0x81
    @spec.CodecId::Eac3 => 0x87
    @spec.CodecId::Scte35 => 0x86
    _ => 0x06
  }
}
