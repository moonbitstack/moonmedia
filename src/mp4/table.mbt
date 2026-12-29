///|
/// would shift a stream whose first edit is one.
fn edit_time(trak : Box) -> Int64 raise Mp4Error {
  let elst = match trak.child("edts") {
    Some(edts) => edts
    None => return 0L
  }
  let raw = match elst.child("elst") {
    Some(box) => box.raw()[:]
    None => return 0L
  }
  let wide = read_u8(raw, 0) == 1
  let count = read_u32(raw, 4)
  let mut at = 8
  for i = 0; i < count; i = i + 1 {
    let (media_time, step) = if wide {
      (read_u64(raw, at + 8), 20)
    } else {
      (read_u32(raw, at + 4).to_int64(), 12)
    }
    if media_time >= 0L {
      return media_time
    }
    at = at + step
  }
  0L
}

///|
/// The three letters of an ISO 639-2/T language, packed five bits at a time.
fn language_of(packed : Int32) -> String {
  let letters = @buffer.Buffer()
  for shift in [10, 5, 0] {
    let code = ((packed >> shift) & 0x1F) + 0x60
    letters.write_byte(code.to_byte())
  }
  @utf8.decode_lossy(letters.contents())
}

///|
/// The codec and the sizes a sample description carries.
fn sample_description(
  stsd : Box,
  kind : TrackKind,
) -> (String, Int32, Int32, Int32, Int32) raise Mp4Error {
  // The entries follow the version, flags and count, as boxes of their own.
  let entries = stsd.boxes()
  if entries.length() == 0 {
    return ("", 0, 0, 0, 0)
  }
  let entry = entries[0]
  let format = entry.type_
  let body = entry.raw()[:]
  // A sample entry starts with the same six fields whatever it describes, then
  // branches: a video entry has its size where an audio entry has its channel
  // count and sample rate, so the fields are read by what the track is.
  let mut width = 0
  let mut height = 0
  let mut sample_rate = 0
  let mut channels = 0
  if kind == Audio {
    if body.length() >= 28 {
      channels = read_u16(body, 16)
      sample_rate = read_u32(body, 24) >> 16
    }
  } else if body.length() >= 78 {
    width = read_u16(body, 24)
    height = read_u16(body, 26)
  }
  let codec = if format == "avc1" || format == "avc3" {
    match entry.child("avcC") {
      Some(avcc) => {
        let config = avcc.raw()[:]
        if config.length() >= 4 {
          format + "." + @base16.encode(config[1:4])
        } else {
          format
        }
      }
      None => format
    }
  } else if format == "mp4a" {
    "mp4a.40.2"
  } else {
    format
  }
  (codec, width, height, sample_rate, channels)
}

///|
/// The samples a sample table describes, in decode order.
///
/// The table is four lists that only mean anything together: how many samples
/// each chunk holds, how big each sample is, where each chunk starts, and how
/// long each sample lasts. Walking them in step is the only way to turn a
/// description into offsets.
fn sample_table(trak : Box) -> Array[Sample] raise Mp4Error {
  let minf = match trak.child("mdia") {
    Some(mdia) => mdia.child("minf")
    None => None
  }
  let stbl = match minf {
    Some(minf) =>
      match minf.child("stbl") {
        Some(stbl) => stbl
        None => return []
      }
    None => return []
  }
  let sizes = sample_sizes(stbl)
  if sizes.length() == 0 {
    return []
  }
  let offsets = chunk_offsets(stbl)
  let runs = sample_to_chunk(stbl)
  let durations = sample_durations(stbl)
  let composition = composition_offsets(stbl, sizes.length())
  let syncs = sync_samples(stbl)
  let samples : Array[Sample] = []
  let mut index = 0
  let mut dts = 0L
  for i = 0; i < runs.length(); i = i + 1 {
    let (first_chunk, per_chunk, _) = runs[i]
    let last_chunk = if i + 1 < runs.length() {
      runs[i + 1].0 - 1
    } else {
      offsets.length()
    }
    for chunk = first_chunk; chunk <= last_chunk; chunk = chunk + 1 {
      if chunk - 1 >= offsets.length() {
        break
      }
      let mut offset = offsets[chunk - 1]
      for i = 0; i < per_chunk; i = i + 1 {
        if index >= sizes.length() {
          break
        }
        let size = sizes[index]
        let duration = if index < durations.length() {
          durations[index]
        } else {
          0L
        }
        let is_sync = match syncs {
          Some(list) => list.contains(index + 1)
          None => true
        }
        samples.push({
          offset,
          size,
          dts,
          duration,
          composition_offset: if index < composition.length() {
            composition[index]
          } else {
            0L
          },
          sync: is_sync,
        })
        offset = offset + size
        dts = dts + duration
        index = index + 1
      }
    }
  }
  samples
}

///|
/// The size of every sample, `stsz` or `stz2`.
fn sample_sizes(stbl : Box) -> Array[Int32] raise Mp4Error {
  let out : Array[Int32] = []
  match stbl.child("stsz") {
    Some(box) => {
      let raw = box.raw()[:]
      let fixed = read_u32(raw, 4)
      let count = read_u32(raw, 8)
      for i = 0; i < count; i = i + 1 {
        out.push(if fixed != 0 { fixed } else { read_u32(raw, 12 + i * 4) })
      }
    }
    None => ()
  }
  out
}

///|
/// Where each chunk starts, `stco` or `co64`.
fn chunk_offsets(stbl : Box) -> Array[Int32] raise Mp4Error {
  let out : Array[Int32] = []
  match stbl.child("stco") {
    Some(box) => {
      let raw = box.raw()[:]
      let count = read_u32(raw, 4)
      for i = 0; i < count; i = i + 1 {
        out.push(read_u32(raw, 8 + i * 4))
      }
    }
    None =>
      match stbl.child("co64") {
        Some(box) => {
          let raw = box.raw()[:]
          let count = read_u32(raw, 4)
          for i = 0; i < count; i = i + 1 {
            out.push(read_u64(raw, 8 + i * 8).to_int())
          }
        }
        None => ()
      }
  }
  out
}

///|
/// How many samples each chunk holds, as runs of (first chunk, per chunk,
/// description index).
fn sample_to_chunk(stbl : Box) -> Array[(Int32, Int32, Int32)] raise Mp4Error {
  let out : Array[(Int32, Int32, Int32)] = []
  match stbl.child("stsc") {
    Some(box) => {
      let raw = box.raw()[:]
      let count = read_u32(raw, 4)
      for i = 0; i < count; i = i + 1 {
        let at = 8 + i * 12
        out.push(
          (read_u32(raw, at), read_u32(raw, at + 4), read_u32(raw, at + 8)),
        )
      }
    }
    None => ()
  }
  out
}

///|
/// How long each sample lasts, expanded from runs, `stts`.
fn sample_durations(stbl : Box) -> Array[Int64] raise Mp4Error {
  let out : Array[Int64] = []
  match stbl.child("stts") {
    Some(box) => {
      let raw = box.raw()[:]
      let count = read_u32(raw, 4)
      for i = 0; i < count; i = i + 1 {
        let at = 8 + i * 8
        let repeat = read_u32(raw, at)
        let delta = read_u32(raw, at + 4).to_int64()
        for i = 0; i < repeat; i = i + 1 {
          out.push(delta)
        }
      }
    }
    None => ()
  }
  out
}

///|
/// The presentation offset of each sample, `ctts`. An absent table means every
/// sample is shown as soon as it is decoded.
fn composition_offsets(
  stbl : Box,
  count : Int32,
) -> Array[Int64] raise Mp4Error {
  let out : Array[Int64] = []
  match stbl.child("ctts") {
    Some(box) => {
      let raw = box.raw()[:]
      let entries = read_u32(raw, 4)
      for i = 0; i < entries; i = i + 1 {
        let at = 8 + i * 8
        let repeat = read_u32(raw, at)
        // Signed: a negative offset means the sample is shown before it is
        // decoded, which is what a stream with B-frames and an offset edit
        // list looks like.
        let offset = read_u32_unsigned(raw, at + 4)
        for i = 0; i < repeat; i = i + 1 {
          out.push(offset)
        }
      }
    }
    None =>
      for i = 0; i < count; i = i + 1 {
        out.push(0L)
      }
  }
  out
}

///|
/// Which samples a player may start on, `stss`. An absent table means all of
/// them, which is what an audio track looks like.
fn sync_samples(stbl : Box) -> Array[Int32]? raise Mp4Error {
  match stbl.child("stss") {
    Some(box) => {
      let raw = box.raw()[:]
      let count = read_u32(raw, 4)
      let out : Array[Int32] = []
      for i = 0; i < count; i = i + 1 {
        out.push(read_u32(raw, 8 + i * 4))
      }
      Some(out)
    }
    None => None
  }
}

///|
/// 64-bit random-access ISO BMFF reader backed by `@moonvar/slice.ByteSource`.
/// Supports files larger than 2 GiB by scanning only box headers and loading
/// `moov` metadata without buffering `mdat`.
pub struct Mp4Reader {
  source : &@slice.ByteSource
  length : Int64
  top_boxes : Array[(String, Int64, Int64)]
  limits : @spec.Limits
}

///|
pub fn Mp4Reader::open(
  source : &@slice.ByteSource,
  limits~ : @spec.Limits = @spec.Limits::default(),
) -> Mp4Reader raise Mp4Error {
  let length = source.length()
  let top_boxes : Array[(String, Int64, Int64)] = []
  let mut pos = 0L
  while pos + 8L <= length {
    let hdr = @slice.read_bytes_at(source, pos, 8) catch {
      _ => raise Malformed(at=pos.to_int(), want="8-byte box header", got="eof")
    }
    let size32 = be_u32(hdr[:], 0).to_uint64().reinterpret_as_int64()
    let kind = @utf8.decode_lossy(hdr[4:8])
    let (box_size, header_len) = if size32 == 1L {
      if pos + 16L > length {
        raise Malformed(
          at=pos.to_int(),
          want="16-byte extended box header",
          got="eof",
        )
      }
      let ext = @slice.read_bytes_at(source, pos + 8L, 8) catch {
        _ =>
          raise Malformed(
            at=pos.to_int(),
            want="8-byte box largesize",
            got="eof",
          )
      }
      (be_u64(ext[:], 0).reinterpret_as_int64(), 16L)
    } else if size32 == 0L {
      (length - pos, 8L)
    } else {
      (size32, 8L)
    }
    if box_size < header_len || pos + box_size > length {
      raise Malformed(
        at=pos.to_int(),
        want="valid box size",
        got=box_size.to_string(),
      )
    }
    top_boxes.push((kind, pos, box_size))
    if top_boxes.length() > limits.max_samples {
      raise Malformed(
        at=pos.to_int(),
        want="box count within limit",
        got=top_boxes.length().to_string(),
      )
    }
    pos += box_size
  }
  { source, length, top_boxes, limits, }
}

///|
/// Read a byte range at a 64-bit offset from the underlying `ByteSource`.
pub fn Mp4Reader::read_range(
  self : Mp4Reader,
  offset : Int64,
  size : Int32,
) -> Bytes raise Mp4Error {
  @slice.read_bytes_at(self.source, offset, size) catch {
    _ => raise Malformed(at=offset.to_int(), want="\{size} bytes", got="eof")
  }
}

///|
/// Read and parse the first top-level box of `kind` (e.g. `"moov"` or `"ftyp"`).
pub fn Mp4Reader::read_box(
  self : Mp4Reader,
  kind : StringView,
) -> Box? raise Mp4Error {
  for entry in self.top_boxes {
    if entry.0[:] == kind {
      let bytes = self.read_range(entry.1, entry.2.to_int())
      let boxes = parse(bytes[:])
      return if boxes.length() > 0 { Some(boxes[0]) } else { None }
    }
  }
  None
}
