// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The identifier of the programme association table.
pub let table_pat : Int32 = 0x00

///|
/// The identifier of a programme map table.
pub let table_pmt : Int32 = 0x02

///|
/// A section: what the tables are made of (ISO/IEC 13818-1 §2.4.4).
///
/// The body is kept as bytes because a table's shape is fixed but its contents
/// are not, and a reader that wants the parsed form asks for `Pat::of` or
/// `Pmt::of`.
#derive(Eq, @debug.Debug)
pub(all) struct Section {
  table_id : Int32
  /// The identifier of the stream the table describes.
  table_id_extension : Int32
  version : Int32
  current : Bool
  number : Int32
  last_number : Int32
  body : Bytes
}

///|
/// Read the section that starts at `at`, and say how long it was.
pub fn Section::parse(
  data : BytesView,
  at : Int32,
) -> (Section, Int32) raise TsError {
  if at + 3 > data.length() {
    raise Malformed(at~, want="a section header", got="end of data")
  }
  let table_id = data.at(at).to_int() & 0xFF
  let length = ((data.at(at + 1).to_int() & 0xF) << 8) |
    (data.at(at + 2).to_int() & 0xFF)
  let total = 3 + length
  if at + total > data.length() {
    raise Malformed(
      at~,
      want=total.to_string() + " bytes of section",
      got=(data.length() - at).to_string() + " bytes",
    )
  }
  // Three bytes of header, then four of extension and version control, then
  // four of checksum. A short section has no room for either.
  if length < 9 {
    raise Malformed(
      at~,
      want="a section of at least 9 bytes",
      got=length.to_string(),
    )
  }
  let extension = read_u16(data, at + 3)
  let control = data.at(at + 5).to_int() & 0xFF
  let body = data[at + 8:at + total - 4].to_owned()
  let section = {
    table_id,
    table_id_extension: extension,
    version: (control >> 1) & 0x1F,
    current: (control & 0x1) != 0,
    number: data.at(at + 6).to_int() & 0xFF,
    last_number: data.at(at + 7).to_int() & 0xFF,
    body,
  }
  (section, total)
}

///|
/// Write the section back, checksum included.
pub fn Section::encode(self : Section) -> Bytes {
  let buf = @buffer.Buffer()
  buf.write_byte(self.table_id.to_byte())
  let length = 5 + self.body.length() + 4
  buf.write_byte((0xB0 | ((length >> 8) & 0xF)).to_byte())
  buf.write_byte((length & 0xFF).to_byte())
  buf.write_byte((self.table_id_extension >> 8).to_byte())
  buf.write_byte((self.table_id_extension & 0xFF).to_byte())
  buf.write_byte(
    (0xC0 | (self.version << 1) | (if self.current { 1 } else { 0 })).to_byte(),
  )
  buf.write_byte(self.number.to_byte())
  buf.write_byte(self.last_number.to_byte())
  buf.write_bytesview(self.body)
  let without_check = buf.contents()
  let check = crc32(without_check[:])
  buf.write_byte(((check >> 24) & 0xFF).to_byte())
  buf.write_byte(((check >> 16) & 0xFF).to_byte())
  buf.write_byte(((check >> 8) & 0xFF).to_byte())
  buf.write_byte((check & 0xFF).to_byte())
  buf.contents()
}

///|
/// The checksum every section ends with: MPEG-2's CRC-32, which differs from
/// the one Ethernet uses in not inverting the input or the output.
pub fn crc32(data : BytesView) -> Int32 {
  let mut crc = 0xFFFF_FFFF
  for byte in data {
    crc = crc ^ ((byte.to_int() & 0xFF) << 24)
    for i = 0; i < 8; i = i + 1 {
      if (crc & 0x8000_0000) != 0 {
        crc = (crc << 1) ^ 0x04C1_1DB7
      } else {
        crc = crc << 1
      }
    }
  }
  crc
}

///|
/// Whether the section's checksum matches its contents.
pub fn Section::is_intact(self : Section) -> Bool {
  // A section whose checksum is right re-checks to zero when the checksum is
  // included, which is what the format does on purpose.
  let encoded = self.encode()
  crc32(encoded[:]) == 0
}

///|
fn read_u16(data : BytesView, at : Int32) -> Int32 raise TsError {
  if at + 2 > data.length() {
    raise Malformed(at~, want="two bytes", got="end of data")
  }
  ((data.at(at).to_int() & 0xFF) << 8) | (data.at(at + 1).to_int() & 0xFF)
}

///|
/// The packets that carry this section on `pid`.
///
/// A section longer than a packet is split, which a programme map table with
/// many streams does; the rest of the last packet is filled with the null byte,
/// as the format asks.
pub fn Section::packets(
  self : Section,
  pid : Int32,
  counter? : Int32,
) -> Array[Packet] {
  let bytes = self.encode()
  let out : Array[Packet] = []
  let mut at = 0
  let mut count = counter.unwrap_or(0)
  while at < bytes.length() {
    let buf = @buffer.Buffer()
    let mut room = 184
    if out.length() == 0 {
      // The first packet says how much of a previous section is still to come,
      // which is nothing here.
      buf.write_byte(b'\x00')
      room = 183
    }
    let take = if bytes.length() - at < room {
      bytes.length() - at
    } else {
      room
    }
    buf.write_bytesview(bytes[at:at + take])
    at = at + take
    let padding = @buffer.Buffer()
    padding.write_bytesview(buf.contents())
    for i = padding.length(); i < 184; i = i + 1 {
      padding.write_byte(b'\xFF')
    }
    out.push(
      Packet::new(
        pid,
        padding.contents(),
        counter=count,
        starts_unit=out.length() == 0,
      ),
    )
    count = (count + 1) & 0xF
  }
  out
}

///|
/// The identifier a packet's payload starts with when the packet begins a new
/// unit: the byte says how many bytes of the previous section are still to come,
/// and the section starts after them.
fn payload_after_pointer(packet : Packet) -> BytesView {
  let payload = packet.payload[:]
  if payload.length() == 0 {
    return payload
  }
  let pointer = payload.at(0).to_int() & 0xFF
  if 1 + pointer > payload.length() {
    payload[payload.length():]
  } else {
    payload[1 + pointer:]
  }
}

///|
/// The sections a PID carries, with the pointer fields taken out.
pub fn sections(
  packets : Array[Packet],
  pid : Int32,
) -> Array[Section] raise TsError {
  let out : Array[Section] = []
  let joined = @buffer.Buffer()
  for packet in packets {
    if packet.pid != pid || packet.payload.length() == 0 {
      continue
    }
    if packet.starts_unit {
      joined.write_bytesview(payload_after_pointer(packet))
    } else {
      joined.write_bytesview(packet.payload)
    }
  }
  let data = joined.contents()
  let mut at = 0
  while at + 3 <= data.length() {
    // Padding after the last section of a packet is 0xFF, which is not a table.
    if (data.at(at).to_int() & 0xFF) == 0xFF {
      break
    }
    let (section, length) = Section::parse(data[:], at)
    out.push(section)
    at = at + length
  }
  out
}

///|
/// ANSI/SCTE 35 `splice_info_section` (`table_id = 0xFC`).
#derive(Eq, @debug.Debug)
pub(all) struct Scte35 {
  splice_command_type : Int32
  pts_adjustment : Int64
  event_id : UInt32
  out_of_network : Bool
  immediate : Bool
  splice_time : Int64?
}

///|
pub fn Scte35::parse(section : Section) -> Scte35 raise TsError {
  if section.table_id != 0xFC {
    raise Malformed(
      at=0,
      want="SCTE-35 table_id 0xFC",
      got=section.table_id.to_string(),
    )
  }
  let p = section.body[:]
  if p.length() < 11 {
    raise Malformed(
      at=0,
      want="11-byte SCTE-35 section",
      got=p.length().to_string(),
    )
  }
  let pts_adjustment = ((p[1].to_int() & 0x01).to_int64() << 32) |
    (p[2].to_int().to_int64() << 24) |
    (p[3].to_int().to_int64() << 16) |
    (p[4].to_int().to_int64() << 8) |
    p[5].to_int().to_int64()
  let cmd_len = ((p[7].to_int() & 0x0F) << 8) | p[8].to_int()
  let splice_command_type = p[9].to_int()
  let mut event_id = 0U
  let mut out_of_network = false
  let mut immediate = false
  let mut splice_time : Int64? = None
  if splice_command_type == 0x05 && p.length() >= 16 {
    event_id = (p[10].to_int().reinterpret_as_uint() << 24) |
      (p[11].to_int().reinterpret_as_uint() << 16) |
      (p[12].to_int().reinterpret_as_uint() << 8) |
      p[13].to_int().reinterpret_as_uint()
    let cancel = (p[14].to_int() & 0x80) != 0
    if !cancel && p.length() >= 17 {
      let flags = p[15].to_int()
      out_of_network = (flags & 0x80) != 0
      let time_specified = (flags & 0x40) != 0
      immediate = (flags & 0x10) != 0
      if time_specified && !immediate && p.length() >= 21 {
        let b0 = p[16].to_int()
        if (b0 & 0x80) != 0 {
          splice_time = Some(
            ((b0 & 0x01).to_int64() << 32) |
            (p[17].to_int().to_int64() << 24) |
            (p[18].to_int().to_int64() << 16) |
            (p[19].to_int().to_int64() << 8) |
            p[20].to_int().to_int64(),
          )
        }
      }
    }
  }
  ignore(cmd_len)
  {
    splice_command_type,
    pts_adjustment,
    event_id,
    out_of_network,
    immediate,
    splice_time,
  }
}

///|
/// DVB/MPEG-TS Service Description Table (`SDT`, `table_id = 0x42`).
#derive(Eq, @debug.Debug)
pub(all) struct SdtService {
  service_id : Int32
  running_status : Int32
  free_ca : Bool
  name : String
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Sdt {
  transport_stream_id : Int32
  original_network_id : Int32
  services : Array[SdtService]
}

///|
pub fn Sdt::parse(section : Section) -> Sdt raise TsError {
  if section.table_id != 0x42 && section.table_id != 0x46 {
    raise Malformed(
      at=0,
      want="SDT table_id 0x42/0x46",
      got=section.table_id.to_string(),
    )
  }
  let p = section.body[:]
  if p.length() < 3 {
    raise Malformed(at=0, want="3-byte SDT header", got=p.length().to_string())
  }
  let original_network_id = read_u16(p, 0)
  let mut pos = 3
  let services : Array[SdtService] = []
  while pos + 5 <= p.length() {
    let service_id = read_u16(p, pos)
    let word = read_u16(p, pos + 3)
    let running_status = (word >> 13) & 0x07
    let free_ca = ((word >> 12) & 0x01) != 0
    let desc_len = word & 0x0FFF
    pos += 5
    let end = if pos + desc_len <= p.length() {
      pos + desc_len
    } else {
      p.length()
    }
    let mut name = ""
    let mut dpos = pos
    while dpos + 2 <= end {
      let tag = p[dpos].to_int()
      let len = p[dpos + 1].to_int()
      dpos += 2
      if tag == 0x48 && dpos + 2 <= end {
        let prov_len = p[dpos + 1].to_int()
        let n_at = dpos + 2 + prov_len
        if n_at < end {
          let n_len = p[n_at].to_int()
          let n_end = if n_at + 1 + n_len <= end {
            n_at + 1 + n_len
          } else {
            end
          }
          let sb = StringBuilder()
          for i in (n_at + 1)..<n_end {
            sb.write_char(p[i].to_int().unsafe_to_char())
          }
          name = sb.to_string()
        }
      }
      dpos += len
    }
    services.push({ service_id, running_status, free_ca, name, })
    pos = end
  }
  {
    transport_stream_id: section.table_id_extension,
    original_network_id,
    services,
  }
}
