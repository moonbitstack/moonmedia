// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Read a playlist.
///
/// A master playlist and a media playlist are told apart by what the file
/// contains, not by a declaration: the presence of a variant stream or a
/// rendition makes it a master. Anything the release does not model is kept in
/// `unknown` and written back, so a playlist using a tag from a later revision
/// survives a round trip.
pub fn Playlist::parse(text : StringView) -> Playlist raise PlaylistError {
  Playlist::parse_lines(split_lines(text))
}

///|
/// What the parser has read so far. Both kinds are gathered as the file is
/// read; which one it was is decided once there is nothing left to read.
priv struct Builder {
  mut version : Int32?
  mut independent_segments : Bool
  mut start : Start?
  defines : Array[Define]
  session_data : Array[SessionData]
  session_keys : Array[Key]
  renditions : Array[Rendition]
  variants : Array[Variant]
  i_frame_streams : Array[IFrameStream]
  mut target_duration : Int32?
  mut media_sequence : Int64
  mut discontinuity_sequence : Int64
  mut playlist_type : PlaylistType?
  mut i_frames_only : Bool
  mut allow_cache : Bool?
  mut end_list : Bool
  mut server_control : ServerControl?
  mut part_inf : Double?
  mut skip : Int32?
  date_ranges : Array[DateRange]
  segments : Array[Segment]
  mut preload_hint : PreloadHint?
  rendition_reports : Array[RenditionReport]
  unknown : Array[String]
  // State that a tag sets and the next segment consumes.
  mut key : Key?
  mut map : InitSection?
  mut discontinuity : Bool
  mut program_date_time : String?
  mut gap : Bool
  mut byte_range : ByteRange?
  mut parts : Array[Part]
  mut duration : Double?
  mut title : String?
  mut pending_variant : Variant?
}

///|
fn Builder::new() -> Builder {
  {
    version: None,
    independent_segments: false,
    start: None,
    defines: [],
    session_data: [],
    session_keys: [],
    renditions: [],
    variants: [],
    i_frame_streams: [],
    target_duration: None,
    media_sequence: 0L,
    discontinuity_sequence: 0L,
    playlist_type: None,
    i_frames_only: false,
    allow_cache: None,
    end_list: false,
    server_control: None,
    part_inf: None,
    skip: None,
    date_ranges: [],
    segments: [],
    preload_hint: None,
    rendition_reports: [],
    unknown: [],
    key: None,
    map: None,
    discontinuity: false,
    program_date_time: None,
    gap: false,
    byte_range: None,
    parts: [],
    duration: None,
    title: None,
    pending_variant: None,
  }
}

///|
/// Whether the file has said anything only a master playlist may say.
fn Builder::looks_master(self : Builder) -> Bool {
  self.variants.length() > 0 ||
  self.i_frame_streams.length() > 0 ||
  self.renditions.length() > 0 ||
  self.session_data.length() > 0 ||
  self.session_keys.length() > 0
}

///|
fn Playlist::parse_lines(
  lines : Array[StringView],
) -> Playlist raise PlaylistError {
  if lines.length() == 0 || lines[0].trim() != "#EXTM3U" {
    let got = if lines.length() == 0 { "" } else { lines[0].trim().to_owned() }
    raise Malformed(at=1, want="#EXTM3U", got~)
  }
  let b = Builder::new()
  for i in 1..<lines.length() {
    let line = lines[i].trim()
    let at = i + 1
    if line.length() == 0 {
      continue
    } else if line[0] != '#' {
      b.take_uri(line, at)
    } else if line == "#EXT-X-INDEPENDENT-SEGMENTS" {
      b.independent_segments = true
    } else if line == "#EXT-X-ENDLIST" {
      b.end_list = true
    } else if line == "#EXT-X-I-FRAMES-ONLY" {
      b.i_frames_only = true
    } else if line == "#EXT-X-DISCONTINUITY" {
      b.discontinuity = true
    } else if line == "#EXT-X-GAP" {
      b.gap = true
    } else if line.has_prefix("#EXTINF:") {
      b.take_extinf(line, at)
    } else if line.has_prefix("#EXT-X-") || line.has_prefix("#EXTM3U") {
      b.take_ext_tag(line, at)
    }
    // Any other `#` line is a comment, which the specification leaves the
    // parser free to ignore.
  }
  b.finish()
}

///|
fn Builder::take_uri(
  self : Builder,
  line : StringView,
  at : Int32,
) -> Unit raise PlaylistError {
  let uri = line.to_owned()
  match self.pending_variant {
    Some(variant) => {
      self.variants.push({ ..variant, uri, })
      self.pending_variant = None
    }
    None =>
      match self.duration {
        None =>
          raise Malformed(at~, want="#EXTINF before a segment URI", got=uri)
        Some(duration) => {
          self.segments.push({
            uri,
            duration,
            title: self.title,
            byte_range: self.byte_range,
            discontinuity: self.discontinuity,
            program_date_time: self.program_date_time,
            gap: self.gap,
            key: self.key,
            map: self.map,
            parts: self.parts,
          })
          self.duration = None
          self.title = None
          self.byte_range = None
          self.discontinuity = false
          self.program_date_time = None
          self.gap = false
          self.parts = []
        }
      }
  }
}

///|
fn Builder::take_extinf(
  self : Builder,
  line : StringView,
  at : Int32,
) -> Unit raise PlaylistError {
  let body = tag_body(line, "#EXTINF:").trim()
  let parsed : (StringView, String?) = match split_once(body, 0x2C) {
    None => (body, None)
    // An empty title is the same as none: the comma after the duration is
    // required either way.
    Some((duration, title)) =>
      (
        duration,
        if title.trim().length() == 0 {
          None
        } else {
          Some(title.to_owned())
        },
      )
  }
  let (duration_text, title) = parsed
  let duration = @string.parse_double(duration_text.trim()) catch {
    _ =>
      raise Malformed(
        at~,
        want="a duration in #EXTINF",
        got=duration_text.to_owned(),
      )
  }
  self.duration = Some(duration)
  self.title = title
}

///|
fn Builder::take_ext_tag(
  self : Builder,
  line : StringView,
  at : Int32,
) -> Unit raise PlaylistError {
  if line.has_prefix("#EXT-X-VERSION:") {
    self.version = Some(bare_int(line, "#EXT-X-VERSION:", at))
  } else if line.has_prefix("#EXT-X-TARGETDURATION:") {
    self.target_duration = Some(bare_int(line, "#EXT-X-TARGETDURATION:", at))
  } else if line.has_prefix("#EXT-X-MEDIA-SEQUENCE:") {
    self.media_sequence = bare_int(line, "#EXT-X-MEDIA-SEQUENCE:", at).to_int64()
  } else if line.has_prefix("#EXT-X-DISCONTINUITY-SEQUENCE:") {
    self.discontinuity_sequence = bare_int(
      line, "#EXT-X-DISCONTINUITY-SEQUENCE:", at,
    ).to_int64()
  } else if line.has_prefix("#EXT-X-PLAYLIST-TYPE:") {
    let value = tag_value(line, "#EXT-X-PLAYLIST-TYPE:").unwrap()
    self.playlist_type = Some(
      if value == "EVENT" {
        PlaylistType::Event
      } else if value == "VOD" {
        PlaylistType::Vod
      } else {
        PlaylistType::Other(value.to_owned())
      },
    )
  } else if line.has_prefix("#EXT-X-ALLOW-CACHE:") {
    let value = tag_value(line, "#EXT-X-ALLOW-CACHE:").unwrap()
    self.allow_cache = Some(value == "YES")
  } else if line.has_prefix("#EXT-X-PROGRAM-DATE-TIME:") {
    self.program_date_time = Some(
      tag_body(line, "#EXT-X-PROGRAM-DATE-TIME:").to_owned(),
    )
  } else if line.has_prefix("#EXT-X-BYTERANGE:") {
    self.byte_range = Some(
      parse_byte_range(tag_body(line, "#EXT-X-BYTERANGE:"), at),
    )
  } else if line.has_prefix("#EXT-X-START:") {
    self.start = Some(
      take_start(Attrs::of(tag_body(line, "#EXT-X-START:"), at)),
    )
  } else if line.has_prefix("#EXT-X-KEY:") {
    self.key = Some(take_key(Attrs::of(tag_body(line, "#EXT-X-KEY:"), at)))
  } else if line.has_prefix("#EXT-X-MAP:") {
    self.map = Some(take_map(Attrs::of(tag_body(line, "#EXT-X-MAP:"), at)))
  } else if line.has_prefix("#EXT-X-PART:") {
    self.parts.push(take_part(Attrs::of(tag_body(line, "#EXT-X-PART:"), at)))
  } else if line.has_prefix("#EXT-X-PART-INF:") {
    let attrs = Attrs::of(tag_body(line, "#EXT-X-PART-INF:"), at)
    self.part_inf = attrs.double("PART-TARGET")
  } else if line.has_prefix("#EXT-X-SERVER-CONTROL:") {
    self.server_control = Some(
      take_server_control(
        Attrs::of(tag_body(line, "#EXT-X-SERVER-CONTROL:"), at),
      ),
    )
  } else if line.has_prefix("#EXT-X-SKIP:") {
    self.skip = Attrs::of(tag_body(line, "#EXT-X-SKIP:"), at).int(
      "SKIPPED-SEGMENTS",
    )
  } else if line.has_prefix("#EXT-X-PRELOAD-HINT:") {
    self.preload_hint = Some(
      take_preload_hint(Attrs::of(tag_body(line, "#EXT-X-PRELOAD-HINT:"), at)),
    )
  } else if line.has_prefix("#EXT-X-RENDITION-REPORT:") {
    self.rendition_reports.push(
      take_rendition_report(
        Attrs::of(tag_body(line, "#EXT-X-RENDITION-REPORT:"), at),
      ),
    )
  } else if line.has_prefix("#EXT-X-DATERANGE:") {
    self.date_ranges.push(
      take_date_range(Attrs::of(tag_body(line, "#EXT-X-DATERANGE:"), at)),
    )
  } else if line.has_prefix("#EXT-X-DEFINE:") {
    self.defines.push(
      take_define(Attrs::of(tag_body(line, "#EXT-X-DEFINE:"), at)),
    )
  } else if line.has_prefix("#EXT-X-SESSION-DATA:") {
    self.session_data.push(
      take_session_data(Attrs::of(tag_body(line, "#EXT-X-SESSION-DATA:"), at)),
    )
  } else if line.has_prefix("#EXT-X-SESSION-KEY:") {
    self.session_keys.push(
      take_key(Attrs::of(tag_body(line, "#EXT-X-SESSION-KEY:"), at)),
    )
  } else if line.has_prefix("#EXT-X-MEDIA:") {
    self.renditions.push(
      take_rendition(Attrs::of(tag_body(line, "#EXT-X-MEDIA:"), at)),
    )
  } else if line.has_prefix("#EXT-X-STREAM-INF:") {
    self.pending_variant = Some(
      take_variant(Attrs::of(tag_body(line, "#EXT-X-STREAM-INF:"), at)),
    )
  } else if line.has_prefix("#EXT-X-I-FRAME-STREAM-INF:") {
    self.i_frame_streams.push(
      take_i_frame_stream(
        Attrs::of(tag_body(line, "#EXT-X-I-FRAME-STREAM-INF:"), at),
      ),
    )
  } else {
    self.unknown.push(line.to_owned())
  }
}

///|
fn Builder::finish(self : Builder) -> Playlist raise PlaylistError {
  if self.pending_variant != None {
    raise Malformed(
      at=self.unknown.length(),
      want="a URI after #EXT-X-STREAM-INF",
      got="end of playlist",
    )
  }
  if self.looks_master() {
    return MasterPlaylist({
      version: self.version,
      independent_segments: self.independent_segments,
      start: self.start,
      defines: self.defines,
      session_data: self.session_data,
      session_keys: self.session_keys,
      renditions: self.renditions,
      variants: self.variants,
      i_frame_streams: self.i_frame_streams,
      unknown: self.unknown,
    })
  }
  let target_duration = match self.target_duration {
    Some(value) => value
    None =>
      raise Malformed(at=1, want="#EXT-X-TARGETDURATION", got="end of playlist")
  }
  MediaPlaylist({
    version: self.version,
    target_duration,
    media_sequence: self.media_sequence,
    discontinuity_sequence: self.discontinuity_sequence,
    playlist_type: self.playlist_type,
    i_frames_only: self.i_frames_only,
    independent_segments: self.independent_segments,
    allow_cache: self.allow_cache,
    end_list: self.end_list,
    start: self.start,
    server_control: self.server_control,
    part_inf: self.part_inf,
    skip: self.skip,
    defines: self.defines,
    date_ranges: self.date_ranges,
    segments: self.segments,
    next_parts: self.parts,
    preload_hint: self.preload_hint,
    rendition_reports: self.rendition_reports,
    unknown: self.unknown,
  })
}
