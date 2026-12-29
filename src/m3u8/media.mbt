// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A byte range inside a resource (RFC 8216 §4.3.2.2).
///
/// `offset` absent means "immediately after the previous range", which is what
/// the tag itself means when the `@` clause is left out. Keeping the two apart
/// matters: a reader that filled in zero would fetch the wrong bytes.
#derive(Eq, @debug.Debug)
pub(all) struct ByteRange {
  mut length : Int64
  mut offset : Int64?
}

///|
/// One range, `length@offset`.
pub fn ByteRange::new(length : Int64, offset? : Int64) -> ByteRange {
  { length, offset, }
}

///|
/// The encryption method `EXT-X-KEY` names (RFC 8216 §4.3.2.4).
///
/// `Other` carries a method this release does not implement, so a playlist that
/// uses one is read and written back unchanged rather than refused.
#derive(Eq, @debug.Debug)
pub(all) enum Cipher {
  None
  Aes128
  SampleAes
  Other(String)
}

///|
/// The method as it appears on the wire.
pub fn Cipher::code(self : Cipher) -> String {
  match self {
    None => "NONE"
    Aes128 => "AES-128"
    SampleAes => "SAMPLE-AES"
    Other(name) => name
  }
}

///|
/// The method a wire value names; `Other` for one this release does not know.
pub fn Cipher::of(code : StringView) -> Cipher {
  if code == "NONE" {
    None
  } else if code == "AES-128" {
    Aes128
  } else if code == "SAMPLE-AES" {
    SampleAes
  } else {
    Other(code.to_owned())
  }
}

///|
/// A key a segment is encrypted with (RFC 8216 §4.3.2.4).
///
/// Segments carry the key that was in force when they were written, not the
/// tag that introduced it: a tag applies to every following segment until it
/// is replaced, and a caller hunting for "what encrypts this segment" should
/// not have to replay the file to find out.
#derive(Eq, @debug.Debug)
pub(all) struct Key {
  mut cipher : Cipher
  mut uri : String?
  mut iv : String?
  mut key_format : String?
  mut key_format_versions : String?
  mut extra : Array[String]
}

///|
/// A key, with the URI that serves it.
pub fn Key::new(
  uri : String,
  cipher? : Cipher,
  iv? : String,
  key_format? : String,
  key_format_versions? : String,
) -> Key {
  {
    cipher: cipher.unwrap_or(Aes128),
    uri: Some(uri),
    iv,
    key_format,
    key_format_versions,
    extra: [],
  }
}

///|
/// Whether the key leaves the stream in the clear.
pub fn Key::is_plain(self : Key) -> Bool {
  self.cipher == Cipher::None
}

///|
/// The initialisation section a segment needs before it can be decoded, the
/// `EXT-X-MAP` tag (RFC 8216 §4.3.2.5).
#derive(Eq, @debug.Debug)
pub(all) struct InitSection {
  mut uri : String
  mut byte_range : ByteRange?
}

///|
/// An initialisation section served from `uri`.
pub fn InitSection::new(uri : String, byte_range? : ByteRange) -> InitSection {
  { uri, byte_range, }
}

///|
/// A partial segment, the unit low-latency HLS publishes before a segment is
/// complete (RFC 8216bis §4.4.4.9).
#derive(Eq, @debug.Debug)
pub(all) struct Part {
  mut uri : String
  mut duration : Double
  mut independent : Bool
  mut byte_range : ByteRange?
  mut gap : Bool
}

///|
/// A part of the segment at `uri` lasting `duration` seconds.
pub fn Part::new(
  uri : String,
  duration : Double,
  independent? : Bool,
  byte_range? : ByteRange,
  gap? : Bool,
) -> Part {
  {
    uri,
    duration,
    independent: independent.unwrap_or(false),
    byte_range,
    gap: gap.unwrap_or(false),
  }
}

///|
/// One media segment: the URI a player fetches and everything the playlist says
/// about it.
#derive(Eq, @debug.Debug)
pub(all) struct Segment {
  mut uri : String
  mut duration : Double
  mut title : String?
  mut byte_range : ByteRange?
  mut discontinuity : Bool
  mut program_date_time : String?
  mut gap : Bool
  mut key : Key?
  mut map : InitSection?
  mut parts : Array[Part]
}

///|
/// A segment at `uri` lasting `duration` seconds.
pub fn Segment::new(
  uri : String,
  duration : Double,
  title? : String,
) -> Segment {
  {
    uri,
    duration,
    title,
    byte_range: None,
    discontinuity: false,
    program_date_time: None,
    gap: false,
    key: None,
    map: None,
    parts: [],
  }
}

///|
/// What kind of playlist a media playlist is (RFC 8216 §4.3.3.5).
#derive(Eq, @debug.Debug)
pub(all) enum PlaylistType {
  Event
  Vod
  Other(String)
}

///|
/// A media playlist: the segments of one rendition (RFC 8216 §4.3.3).
#derive(Eq, @debug.Debug)
pub(all) struct MediaPlaylist {
  mut version : Int32?
  mut target_duration : Int32
  mut media_sequence : Int64
  mut discontinuity_sequence : Int64
  mut playlist_type : PlaylistType?
  mut i_frames_only : Bool
  mut independent_segments : Bool
  mut allow_cache : Bool?
  mut end_list : Bool
  mut start : Start?
  mut server_control : ServerControl?
  mut part_inf : Double?
  mut skip : Int32?
  mut defines : Array[Define]
  mut date_ranges : Array[DateRange]
  mut segments : Array[Segment]
  mut next_parts : Array[Part]
  mut preload_hint : PreloadHint?
  mut rendition_reports : Array[RenditionReport]
  mut unknown : Array[String]
}

///|
/// An empty media playlist whose segments are at most `target_duration`
/// seconds long, which the specification requires to be present.
pub fn MediaPlaylist::new(target_duration : Int32) -> MediaPlaylist {
  {
    version: None,
    target_duration,
    media_sequence: 0L,
    discontinuity_sequence: 0L,
    playlist_type: None,
    i_frames_only: false,
    independent_segments: false,
    allow_cache: None,
    end_list: false,
    start: None,
    server_control: None,
    part_inf: None,
    skip: None,
    defines: [],
    date_ranges: [],
    segments: [],
    next_parts: [],
    preload_hint: None,
    rendition_reports: [],
    unknown: [],
  }
}

///|
/// Generate an LL-HLS delta playlist (`#EXT-X-SKIP:SKIPPED-SEGMENTS=...`)
/// skipping the first `skip_segments` segments.
pub fn MediaPlaylist::delta(
  self : MediaPlaylist,
  skip_segments : Int32,
) -> MediaPlaylist {
  let n = if skip_segments < 0 {
    0
  } else if skip_segments > self.segments.length() {
    self.segments.length()
  } else {
    skip_segments
  }
  let kept : Array[Segment] = []
  for i in n..<self.segments.length() {
    kept.push(self.segments[i])
  }
  { ..self, skip: Some(n), segments: kept, }
}

///|
fn push_opt_str(
  out : Array[String],
  name : StringView,
  v : String?,
  quote~ : Bool = true,
) -> Unit {
  match v {
    Some(s) => out.push(if quote { quoted(name, s) } else { attr(name, s) })
    None => ()
  }
}

///|
fn push_opt_int(out : Array[String], name : StringView, v : Int32?) -> Unit {
  match v {
    Some(n) => out.push(int_attr(name, n))
    None => ()
  }
}

///|
fn push_opt_dbl(out : Array[String], name : StringView, v : Double?) -> Unit {
  match v {
    Some(d) => out.push(double_attr(name, d))
    None => ()
  }
}

///|
fn variant_attrs(v : Variant) -> Array[String] {
  let out : Array[String] = []
  push_opt_int(out, "BANDWIDTH", v.bandwidth)
  push_opt_int(out, "AVERAGE-BANDWIDTH", v.average_bandwidth)
  push_opt_str(out, "CODECS", v.codecs)
  match v.resolution {
    Some(r) => out.push(attr("RESOLUTION", "\{r.width}x\{r.height}"))
    None => ()
  }
  push_opt_dbl(out, "FRAME-RATE", v.frame_rate)
  push_opt_str(out, "VIDEO-RANGE", v.video_range, quote=false)
  push_opt_str(out, "HDCP-LEVEL", v.hdcp_level, quote=false)
  push_opt_str(out, "AUDIO", v.audio)
  push_opt_str(out, "VIDEO", v.video)
  push_opt_str(out, "SUBTITLES", v.subtitles)
  match v.closed_captions {
    Some(s) => out.push(text_attr("CLOSED-CAPTIONS", s))
    None => ()
  }
  push_opt_str(out, "PATHWAY-ID", v.pathway_id)
  push_opt_str(out, "STABLE-VARIANT-ID", v.stable_variant_id)
  for f in v.extra {
    out.push(f)
  }
  out
}

///|
fn rendition_attrs(r : Rendition) -> Array[String] {
  let out : Array[String] = [
    attr("TYPE", r.kind.code()),
    quoted("GROUP-ID", r.group_id),
    quoted("NAME", r.name),
    flag_attr("DEFAULT", r.default),
    flag_attr("AUTOSELECT", r.autoselect),
  ]
  push_opt_str(out, "LANGUAGE", r.language)
  push_opt_str(out, "ASSOC-LANGUAGE", r.assoc_language)
  if r.forced {
    out.push(attr("FORCED", "YES"))
  }
  push_opt_str(out, "INSTREAM-ID", r.instream_id)
  push_opt_str(out, "CHARACTERISTICS", r.characteristics)
  push_opt_str(out, "CHANNELS", r.channels)
  push_opt_str(out, "STABLE-RENDITION-ID", r.stable_rendition_id)
  push_opt_str(out, "PATHWAY-ID", r.pathway_id)
  push_opt_str(out, "URI", r.uri)
  for f in r.extra {
    out.push(f)
  }
  out
}

///|
fn i_frame_attrs(s : IFrameStream) -> Array[String] {
  let out : Array[String] = []
  push_opt_int(out, "BANDWIDTH", s.bandwidth)
  push_opt_int(out, "AVERAGE-BANDWIDTH", s.average_bandwidth)
  push_opt_str(out, "CODECS", s.codecs)
  match s.resolution {
    Some(r) => out.push(attr("RESOLUTION", "\{r.width}x\{r.height}"))
    None => ()
  }
  push_opt_str(out, "VIDEO-RANGE", s.video_range, quote=false)
  push_opt_str(out, "HDCP-LEVEL", s.hdcp_level, quote=false)
  push_opt_str(out, "PATHWAY-ID", s.pathway_id)
  push_opt_str(out, "STABLE-VARIANT-ID", s.stable_variant_id)
  out.push(quoted("URI", s.uri))
  for f in s.extra {
    out.push(f)
  }
  out
}

///|
fn session_data_attrs(d : SessionData) -> Array[String] {
  let out : Array[String] = [quoted("DATA-ID", d.data_id)]
  push_opt_str(out, "VALUE", d.value)
  push_opt_str(out, "URI", d.uri)
  push_opt_str(out, "LANGUAGE", d.language)
  for f in d.extra {
    out.push(f)
  }
  out
}
