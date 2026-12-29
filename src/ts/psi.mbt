///|
/// One entry of a programme association table.
#derive(Eq, @debug.Debug)
pub(all) struct Program {
  number : Int32
  /// The identifier of the packet that carries this programme's map table, or
  /// the network information table when `number` is zero.
  pid : Int32
}

///|
/// A programme of `number` whose map table is on `pid`.
pub fn Program::new(number : Int32, pid : Int32) -> Program {
  { number, pid, }
}

///|
/// The programme association table: which programme is on which identifier.
#derive(Eq, @debug.Debug)
pub(all) struct Pat {
  transport_stream : Int32
  version : Int32
  programs : Array[Program]
}

///|
/// Read a programme association table.
pub fn Pat::of(section : Section) -> Pat raise TsError {
  if section.table_id != table_pat {
    raise Malformed(
      at=0,
      want="a table with identifier 0",
      got=section.table_id.to_string(),
    )
  }
  let programs : Array[Program] = []
  let body = section.body[:]
  let mut at = 0
  while at + 4 <= body.length() {
    programs.push({
      number: read_u16(body, at),
      pid: read_u16(body, at + 2) & 0x1FFF,
    })
    at = at + 4
  }
  {
    transport_stream: section.table_id_extension,
    version: section.version,
    programs,
  }
}

///|
/// A table of `programs` for the stream `transport_stream`.
pub fn Pat::new(
  transport_stream? : Int32,
  version? : Int32,
  programs? : Array[Program],
) -> Pat {
  {
    transport_stream: transport_stream.unwrap_or(1),
    version: version.unwrap_or(0),
    programs: programs.unwrap_or([]),
  }
}

///|
/// The section a programme association table is written as.
pub fn Pat::section(self : Pat) -> Section {
  let body = @buffer.Buffer()
  for program in self.programs {
    body.write_byte(((program.number >> 8) & 0xFF).to_byte())
    body.write_byte((program.number & 0xFF).to_byte())
    body.write_byte((0xE0 | ((program.pid >> 8) & 0x1F)).to_byte())
    body.write_byte((program.pid & 0xFF).to_byte())
  }
  Section::new(
    table_id=table_pat,
    extension=self.transport_stream,
    version=self.version,
    body=body.contents(),
  )
}

///|
/// Write a programme association table.
pub fn Pat::encode(self : Pat) -> Bytes {
  self.section().encode()
}

///|
/// A section built from its parts, with one section in the set.
pub fn Section::new(
  table_id? : Int32,
  extension? : Int32,
  version? : Int32,
  number? : Int32,
  last_number? : Int32,
  body? : Bytes,
) -> Section {
  {
    table_id: table_id.unwrap_or(0),
    table_id_extension: extension.unwrap_or(0),
    version: version.unwrap_or(0),
    current: true,
    number: number.unwrap_or(0),
    last_number: last_number.unwrap_or(0),
    body: body.unwrap_or(b""),
  }
}

///|
/// One elementary stream a programme carries.
#derive(Eq, @debug.Debug)
pub(all) struct Stream {
  /// What the stream is: 0x1B is H.264, 0x0F is AAC in ADTS, 0x24 is HEVC.
  stream_type : Int32
  pid : Int32
  /// The descriptors as they came, tag, length and payload together.
  descriptors : Bytes
}

///|
/// A stream of `stream_type` on `pid`, with the descriptors that describe it.
pub fn Stream::new(
  stream_type : Int32,
  pid : Int32,
  descriptors? : Bytes,
) -> Stream {
  { stream_type, pid, descriptors: descriptors.unwrap_or(b""), }
}

///|
/// The programme map table: what a programme is made of, and which packet
/// carries its clock.
#derive(Eq, @debug.Debug)
pub(all) struct Pmt {
  program : Int32
  pcr_pid : Int32
  version : Int32
  descriptors : Bytes
  streams : Array[Stream]
}

///|
/// Read a programme map table.
pub fn Pmt::of(section : Section) -> Pmt raise TsError {
  if section.table_id != table_pmt {
    raise Malformed(
      at=0,
      want="a table with identifier 2",
      got=section.table_id.to_string(),
    )
  }
  let body = section.body[:]
  if body.length() < 4 {
    raise Malformed(
      at=0,
      want="a programme map table body",
      got=body.length().to_string() + " bytes",
    )
  }
  let pcr_pid = read_u16(body, 0) & 0x1FFF
  let info_length = read_u16(body, 2) & 0x0FFF
  if 4 + info_length > body.length() {
    raise Malformed(
      at=0,
      want="programme descriptors inside the table",
      got=info_length.to_string() + " bytes",
    )
  }
  let descriptors = body[4:4 + info_length].to_owned()
  let streams : Array[Stream] = []
  let mut at = 4 + info_length
  while at + 5 <= body.length() {
    let stream_type = body.at(at).to_int() & 0xFF
    let pid = read_u16(body, at + 1) & 0x1FFF
    let length = read_u16(body, at + 3) & 0x0FFF
    if at + 5 + length > body.length() {
      raise Malformed(
        at~,
        want="a stream's descriptors inside the table",
        got=length.to_string() + " bytes",
      )
    }
    streams.push({
      stream_type,
      pid,
      descriptors: body[at + 5:at + 5 + length].to_owned(),
    })
    at = at + 5 + length
  }
  {
    program: section.table_id_extension,
    pcr_pid,
    version: section.version,
    descriptors,
    streams,
  }
}

///|
/// A table of `streams` for programme `program`, timed by `pcr_pid`.
pub fn Pmt::new(
  program? : Int32,
  pcr_pid? : Int32,
  version? : Int32,
  descriptors? : Bytes,
  streams? : Array[Stream],
) -> Pmt {
  {
    program: program.unwrap_or(1),
    pcr_pid: pcr_pid.unwrap_or(0x100),
    version: version.unwrap_or(0),
    descriptors: descriptors.unwrap_or(b""),
    streams: streams.unwrap_or([]),
  }
}

///|
/// The section a programme map table is written as.
pub fn Pmt::section(self : Pmt) -> Section {
  let body = @buffer.Buffer()
  body.write_byte((0xE0 | ((self.pcr_pid >> 8) & 0x1F)).to_byte())
  body.write_byte((self.pcr_pid & 0xFF).to_byte())
  body.write_byte((0xF0 | ((self.descriptors.length() >> 8) & 0xF)).to_byte())
  body.write_byte((self.descriptors.length() & 0xFF).to_byte())
  body.write_bytesview(self.descriptors)
  for stream in self.streams {
    body.write_byte(stream.stream_type.to_byte())
    body.write_byte((0xE0 | ((stream.pid >> 8) & 0x1F)).to_byte())
    body.write_byte((stream.pid & 0xFF).to_byte())
    body.write_byte(
      (0xF0 | ((stream.descriptors.length() >> 8) & 0xF)).to_byte(),
    )
    body.write_byte((stream.descriptors.length() & 0xFF).to_byte())
    body.write_bytesview(stream.descriptors)
  }
  Section::new(
    table_id=table_pmt,
    extension=self.program,
    version=self.version,
    body=body.contents(),
  )
}

///|
/// Write a programme map table.
pub fn Pmt::encode(self : Pmt) -> Bytes {
  self.section().encode()
}

///|
/// Incremental MPEG-TS demuxer implementing `@spec.Demuxer`.
pub struct TsDemuxer {
  mut remainder : Array[Byte]
  mut pmt_pid : Int32
  track_list : Array[@spec.TrackInfo]
  pid_to_pes : Map[Int32, Array[Byte]]
  pid_to_pts : Map[Int32, Int64]
  pid_to_dts : Map[Int32, Int64]
}

///|
pub fn TsDemuxer::new() -> TsDemuxer {
  {
    remainder: [],
    pmt_pid: -1,
    track_list: [],
    pid_to_pes: {},
    pid_to_pts: {},
    pid_to_dts: {},
  }
}

///|
fn TsDemuxer::flush_pes(
  self : TsDemuxer,
  pid : Int32,
  events : Array[@spec.DemuxEvent],
) -> Unit {
  match self.pid_to_pes.get(pid) {
    Some(buf) if buf.length() > 0 => {
      let pts = self.pid_to_pts.get(pid).unwrap_or(0L)
      let dts = self.pid_to_dts.get(pid).unwrap_or(pts)
      events.push(
        @spec.DemuxEvent::Packet(
          @spec.MediaPacket::new(
            pid,
            pts,
            dts,
            0L,
            true,
            Bytes::from_array(buf),
          ),
        ),
      )
      self.pid_to_pes[pid] = []
    }
    _ => ()
  }
}

///|
pub impl @spec.Demuxer for TsDemuxer with fn tracks(self) {
  self.track_list
}

///|
pub impl @spec.Demuxer for TsDemuxer with fn push(self, chunk) {
  for i in 0..<chunk.length() {
    self.remainder.push(chunk[i])
  }
  let events : Array[@spec.DemuxEvent] = []
  let mut pos = 0
  while pos + 188 <= self.remainder.length() {
    if self.remainder[pos] != b'\x47' {
      pos += 1
      continue
    }
    let pkt_bytes = Bytes::from_array(self.remainder[pos:pos + 188])
    pos += 188
    let pkt = Packet::parse(pkt_bytes[:]) catch { _ => continue }
    if pkt.pid == 0 {
      if pkt.payload.length() > 1 && pkt.starts_unit {
        let sec_start = 1 + pkt.payload[0].to_int()
        if sec_start < pkt.payload.length() {
          let (sec, _) = Section::parse(pkt.payload[sec_start:], 0) catch {
            _ => continue
          }
          let pat = Pat::of(sec) catch { _ => continue }
          for prog in pat.programs {
            if prog.number != 0 {
              self.pmt_pid = prog.pid
              break
            }
          }
        }
      }
    } else if pkt.pid == self.pmt_pid && self.pmt_pid > 0 {
      if pkt.payload.length() > 1 && pkt.starts_unit {
        let sec_start = 1 + pkt.payload[0].to_int()
        if sec_start < pkt.payload.length() {
          let (sec, _) = Section::parse(pkt.payload[sec_start:], 0) catch {
            _ => continue
          }
          let pmt = Pmt::of(sec) catch { _ => continue }
          self.track_list.clear()
          for st in pmt.streams {
            let codec = stream_type_to_codec(st.stream_type)
            let kind = if codec.is_video() {
              @spec.TrackKind::Video
            } else if codec.is_audio() {
              @spec.TrackKind::Audio
            } else {
              @spec.TrackKind::Data
            }
            let info = @spec.TrackInfo::new(st.pid, kind, codec, @spec.tb_90khz)
            self.track_list.push(info)
            events.push(@spec.DemuxEvent::Track(info))
          }
        }
      }
    } else if self.pid_to_pes.contains(pkt.pid) || pkt.starts_unit {
      if pkt.starts_unit {
        self.flush_pes(pkt.pid, events)
        let pes = Pes::parse(pkt.payload[:]) catch { _ => continue }
        let pts = pes.pts().unwrap_or(0L)
        let dts = pes.dts().unwrap_or(pts)
        self.pid_to_pts[pkt.pid] = pts
        self.pid_to_dts[pkt.pid] = dts
        let arr : Array[Byte] = []
        for i in 0..<pes.data.length() {
          arr.push(pes.data[i])
        }
        self.pid_to_pes[pkt.pid] = arr
      } else {
        match self.pid_to_pes.get(pkt.pid) {
          Some(arr) =>
            for i in 0..<pkt.payload.length() {
              arr.push(pkt.payload[i])
            }
          None => ()
        }
      }
    }
  }
  if pos > 0 {
    let rest : Array[Byte] = []
    for i in pos..<self.remainder.length() {
      rest.push(self.remainder[i])
    }
    self.remainder = rest
  }
  events
}

///|
pub impl @spec.Demuxer for TsDemuxer with fn finish(self) {
  let events : Array[@spec.DemuxEvent] = []
  let pids : Array[Int32] = []
  for pid, _ in self.pid_to_pes {
    pids.push(pid)
  }
  for pid in pids {
    self.flush_pes(pid, events)
  }
  events.push(@spec.DemuxEvent::EndOfStream)
  events
}
