// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Write a playlist back out.
///
/// Tags are written in the order the specification lists them rather than the
/// order they were read, except inside a segment, where the order the file had
/// is the order players expect to see: the key and the map apply to the segment
/// that follows, so they come first, and `#EXTINF` immediately precedes its URI.
pub fn Playlist::encode(self : Playlist) -> String {
  match self {
    MasterPlaylist(master) => master.encode()
    MediaPlaylist(media) => media.encode()
  }
}

///|
fn line(buf : @buffer.Buffer, text : StringView) -> Unit {
  buf.write_string_utf8(text)
  buf.write_byte(b'\n')
}

///|
/// The bytes written so far, as text. `Buffer::to_string` is the display form of
/// the buffer rather than its contents, so the contents are decoded instead;
/// they are UTF-8 by construction, every write having come from a `StringView`.
fn text_of(buf : @buffer.Buffer) -> String {
  @utf8.decode_lossy(buf.contents())
}

///|
/// `NAME=value`.
fn attr(name : StringView, value : StringView) -> String {
  name.to_owned() + "=" + value.to_owned()
}

///|
/// `NAME="value"`.
fn quoted(name : StringView, value : StringView) -> String {
  name.to_owned() + "=\"" + value.to_owned() + "\""
}

///|
/// An attribute list as one comma-separated string.
fn join_attrs(attrs : Array[String]) -> String {
  let buf = @buffer.Buffer()
  for i = 0; i < attrs.length(); i = i + 1 {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8(attrs[i])
  }
  text_of(buf)
}

///|
/// Write a tag line, `#EXT-X-VERSION:6` or `#EXT-X-ENDLIST`.
fn tag(buf : @buffer.Buffer, name : StringView, attrs : Array[String]) -> Unit {
  if attrs.length() == 0 {
    line(buf, name)
  } else {
    line(buf, name + ":" + join_attrs(attrs))
  }
}

///|
/// Whether a value of this attribute is written in quotes. The specification
/// fixes the form per attribute name, so a reader that kept the quotes would
/// not be able to tell a quoted enumerated string from a bare one.
fn needs_quotes(name : StringView) -> Bool {
  let names = [
    "URI", "LANGUAGE", "ASSOC-LANGUAGE", "NAME", "GROUP-ID", "STABLE-VARIANT-ID",
    "STABLE-RENDITION-ID", "AUDIO", "VIDEO", "SUBTITLES", "CLOSED-CAPTIONS", "CODECS",
    "PATHWAY-ID", "VALUE", "QUERYPARAM", "CLASS", "ID", "START-DATE", "END-DATE",
    "CHARACTERISTICS", "CHANNELS", "KEYFORMAT", "KEYFORMATVERSIONS",
  ]
  for candidate in names {
    if name == candidate {
      return true
    }
  }
  // A client attribute is defined by whoever invented it, and every one in the
  // wild is quoted.
  name.has_prefix("X-")
}

///|
/// `NAME=value`, quoted when the attribute's grammar says so.
fn text_attr(name : StringView, value : StringView) -> String {
  if name == "CLOSED-CAPTIONS" && value == "NONE" {
    return attr(name, value)
  }
  if needs_quotes(name) {
    quoted(name, value)
  } else {
    attr(name, value)
  }
}

///|
/// `NAME=123`.
fn int_attr(name : StringView, value : Int32) -> String {
  attr(name, value.to_string())
}

///|
/// `NAME=123`.
fn int64_attr(name : StringView, value : Int64) -> String {
  attr(name, value.to_string())
}

///|
/// `NAME=1.5`.
fn double_attr(name : StringView, value : Double) -> String {
  attr(name, compact(value))
}

///|
/// A duration as the shortest text that reads back as the same number. `9.009`
/// stays `9.009`; a whole number loses the `.0` the specification never had.
fn compact(value : Double) -> String {
  if value == value.floor() && value.abs() < 1.0e15 {
    value.to_int64().to_string()
  } else {
    value.to_string()
  }
}

///|
/// `NAME=YES` or `NAME=NO`.
fn flag_attr(name : StringView, value : Bool) -> String {
  attr(name, if value { "YES" } else { "NO" })
}

///|
/// A byte range, `n@o`.
fn byte_range_text(range : ByteRange) -> String {
  match range.offset {
    Some(offset) => range.length.to_string() + "@" + offset.to_string()
    None => range.length.to_string()
  }
}

///|
/// The attributes of a key.
fn key_attrs(key : Key) -> Array[String] {
  let out : Array[String] = []
  out.push(attr("METHOD", key.cipher.code()))
  if key.cipher != Cipher::None {
    match key.uri {
      Some(uri) => out.push(quoted("URI", uri))
      None => ()
    }
    match key.iv {
      Some(iv) => out.push(attr("IV", iv))
      None => ()
    }
    match key.key_format {
      Some(format) => out.push(quoted("KEYFORMAT", format))
      None => ()
    }
    match key.key_format_versions {
      Some(versions) => out.push(quoted("KEYFORMATVERSIONS", versions))
      None => ()
    }
  }
  for fragment in key.extra {
    out.push(fragment)
  }
  out
}

///|
/// The attributes of an initialisation section.
fn map_attrs(map : InitSection) -> Array[String] {
  let out : Array[String] = [quoted("URI", map.uri)]
  match map.byte_range {
    Some(range) => out.push(quoted("BYTERANGE", byte_range_text(range)))
    None => ()
  }
  out
}

///|
/// The attributes of a partial segment.
fn part_attrs(part : Part) -> Array[String] {
  let out : Array[String] = [
    double_attr("DURATION", part.duration),
    quoted("URI", part.uri),
  ]
  if part.independent {
    out.push(attr("INDEPENDENT", "YES"))
  }
  match part.byte_range {
    Some(range) => out.push(quoted("BYTERANGE", byte_range_text(range)))
    None => ()
  }
  if part.gap {
    out.push(attr("GAP", "YES"))
  }
  out
}

///|
pub fn Master::encode(self : Master) -> String {
  let buf = @buffer.Buffer()
  line(buf, "#EXTM3U")
  match self.version {
    Some(value) => tag(buf, "#EXT-X-VERSION", [value.to_string()])
    None => ()
  }
  if self.independent_segments {
    line(buf, "#EXT-X-INDEPENDENT-SEGMENTS")
  }
  match self.start {
    Some(value) => tag(buf, "#EXT-X-START", start_attrs(value))
    None => ()
  }
  for variable in self.defines {
    tag(buf, "#EXT-X-DEFINE", define_attrs(variable))
  }
  for data in self.session_data {
    tag(buf, "#EXT-X-SESSION-DATA", session_data_attrs(data))
  }
  for key in self.session_keys {
    tag(buf, "#EXT-X-SESSION-KEY", key_attrs(key))
  }
  for rendition in self.renditions {
    tag(buf, "#EXT-X-MEDIA", rendition_attrs(rendition))
  }
  for variant in self.variants {
    tag(buf, "#EXT-X-STREAM-INF", variant_attrs(variant))
    line(buf, variant.uri)
  }
  for stream in self.i_frame_streams {
    tag(buf, "#EXT-X-I-FRAME-STREAM-INF", i_frame_attrs(stream))
  }
  for unknown in self.unknown {
    line(buf, unknown)
  }
  text_of(buf)
}

///|
pub fn MediaPlaylist::encode(self : MediaPlaylist) -> String {
  let buf = @buffer.Buffer()
  line(buf, "#EXTM3U")
  match self.version {
    Some(value) => tag(buf, "#EXT-X-VERSION", [value.to_string()])
    None => ()
  }
  tag(buf, "#EXT-X-TARGETDURATION", [self.target_duration.to_string()])
  if self.media_sequence != 0L {
    tag(buf, "#EXT-X-MEDIA-SEQUENCE", [self.media_sequence.to_string()])
  }
  if self.discontinuity_sequence != 0L {
    tag(buf, "#EXT-X-DISCONTINUITY-SEQUENCE", [
      self.discontinuity_sequence.to_string(),
    ])
  }
  match self.playlist_type {
    Some(value) =>
      tag(buf, "#EXT-X-PLAYLIST-TYPE", [
        match value {
          Event => "EVENT"
          Vod => "VOD"
          Other(name) => name
        },
      ])
    None => ()
  }
  if self.i_frames_only {
    line(buf, "#EXT-X-I-FRAMES-ONLY")
  }
  match self.allow_cache {
    Some(value) =>
      tag(buf, "#EXT-X-ALLOW-CACHE", [if value { "YES" } else { "NO" }])
    None => ()
  }
  if self.independent_segments {
    line(buf, "#EXT-X-INDEPENDENT-SEGMENTS")
  }
  match self.start {
    Some(value) => tag(buf, "#EXT-X-START", start_attrs(value))
    None => ()
  }
  match self.server_control {
    Some(value) =>
      tag(buf, "#EXT-X-SERVER-CONTROL", server_control_attrs(value))
    None => ()
  }
  match self.part_inf {
    Some(value) =>
      tag(buf, "#EXT-X-PART-INF", [double_attr("PART-TARGET", value)])
    None => ()
  }
  match self.skip {
    Some(value) =>
      tag(buf, "#EXT-X-SKIP", [int_attr("SKIPPED-SEGMENTS", value)])
    None => ()
  }
  for variable in self.defines {
    tag(buf, "#EXT-X-DEFINE", define_attrs(variable))
  }
  for interval in self.date_ranges {
    tag(buf, "#EXT-X-DATERANGE", date_range_attrs(interval))
  }
  let mut key : Key? = None
  let mut map : InitSection? = None
  for segment in self.segments {
    if segment.key != key {
      match segment.key {
        Some(value) => tag(buf, "#EXT-X-KEY", key_attrs(value))
        None => ()
      }
      key = segment.key
    }
    if segment.map != map {
      match segment.map {
        Some(value) => tag(buf, "#EXT-X-MAP", map_attrs(value))
        None => ()
      }
      map = segment.map
    }
    if segment.discontinuity {
      line(buf, "#EXT-X-DISCONTINUITY")
    }
    match segment.program_date_time {
      Some(value) => tag(buf, "#EXT-X-PROGRAM-DATE-TIME", [value])
      None => ()
    }
    if segment.gap {
      line(buf, "#EXT-X-GAP")
    }
    match segment.byte_range {
      Some(range) => tag(buf, "#EXT-X-BYTERANGE", [byte_range_text(range)])
      None => ()
    }
    for part in segment.parts {
      tag(buf, "#EXT-X-PART", part_attrs(part))
    }
    let title = match segment.title {
      Some(value) => value
      None => ""
    }
    tag(buf, "#EXTINF", [compact(segment.duration) + "," + title])
    line(buf, segment.uri)
  }
  for part in self.next_parts {
    tag(buf, "#EXT-X-PART", part_attrs(part))
  }
  match self.preload_hint {
    Some(value) => tag(buf, "#EXT-X-PRELOAD-HINT", preload_hint_attrs(value))
    None => ()
  }
  for report in self.rendition_reports {
    tag(buf, "#EXT-X-RENDITION-REPORT", rendition_report_attrs(report))
  }
  if self.end_list {
    line(buf, "#EXT-X-ENDLIST")
  }
  for unknown in self.unknown {
    line(buf, unknown)
  }
  text_of(buf)
}
