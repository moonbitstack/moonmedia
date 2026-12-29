///|
/// A frame size, `1920x1080`.
#derive(Eq, @debug.Debug)
pub(all) struct Resolution {
  mut width : Int32
  mut height : Int32
}

///|
/// A video size in pixels.
pub fn Resolution::new(width : Int32, height : Int32) -> Resolution {
  { width, height, }
}

///|
/// One rendition of a master playlist, the body of `EXT-X-STREAM-INF`
/// (RFC 8216 §4.3.4.2).
#derive(Eq, @debug.Debug)
pub(all) struct Variant {
  mut uri : String
  mut bandwidth : Int32?
  mut average_bandwidth : Int32?
  mut codecs : String?
  mut resolution : Resolution?
  mut frame_rate : Double?
  mut hdcp_level : String?
  mut audio : String?
  mut video : String?
  mut subtitles : String?
  mut closed_captions : String?
  mut video_range : String?
  mut pathway_id : String?
  mut stable_variant_id : String?
  mut extra : Array[String]
}

///|
/// A variant streaming `uri`, using `bandwidth` bits per second.
pub fn Variant::new(
  uri : String,
  bandwidth? : Int32,
  codecs? : String,
) -> Variant {
  {
    uri,
    bandwidth,
    average_bandwidth: None,
    codecs,
    resolution: None,
    frame_rate: None,
    hdcp_level: None,
    audio: None,
    video: None,
    subtitles: None,
    closed_captions: None,
    video_range: None,
    pathway_id: None,
    stable_variant_id: None,
    extra: [],
  }
}

///|
/// What an `EXT-X-MEDIA` rendition carries (RFC 8216 §4.3.4.1).
#derive(Eq, @debug.Debug)
pub(all) enum MediaKind {
  Audio
  Video
  Subtitles
  ClosedCaptions
  Other(String)
}

///|
/// The kind as it appears on the wire.
pub fn MediaKind::code(self : MediaKind) -> String {
  match self {
    Audio => "AUDIO"
    Video => "VIDEO"
    Subtitles => "SUBTITLES"
    ClosedCaptions => "CLOSED-CAPTIONS"
    Other(name) => name
  }
}

///|
/// The kind a wire value names.
pub fn MediaKind::of(code : StringView) -> MediaKind {
  if code == "AUDIO" {
    Audio
  } else if code == "VIDEO" {
    Video
  } else if code == "SUBTITLES" {
    Subtitles
  } else if code == "CLOSED-CAPTIONS" {
    ClosedCaptions
  } else {
    Other(code.to_owned())
  }
}

///|
/// An alternative rendition a variant can switch to (RFC 8216 §4.3.4.1).
#derive(Eq, @debug.Debug)
pub(all) struct Rendition {
  mut kind : MediaKind
  mut group_id : String
  mut name : String
  mut uri : String?
  mut language : String?
  mut assoc_language : String?
  mut characteristics : String?
  mut channels : String?
  mut instream_id : String?
  mut stable_rendition_id : String?
  mut pathway_id : String?
  mut default : Bool
  mut autoselect : Bool
  mut forced : Bool
  mut extra : Array[String]
}

///|
/// A rendition called `name` in the group `group_id`.
pub fn Rendition::new(
  kind : MediaKind,
  group_id : String,
  name : String,
  uri? : String,
) -> Rendition {
  {
    kind,
    group_id,
    name,
    uri,
    language: None,
    assoc_language: None,
    characteristics: None,
    channels: None,
    instream_id: None,
    stable_rendition_id: None,
    pathway_id: None,
    default: false,
    autoselect: false,
    forced: false,
    extra: [],
  }
}

///|
/// An I-frame only rendition, `EXT-X-I-FRAME-STREAM-INF` (RFC 8216 §4.3.4.3).
#derive(Eq, @debug.Debug)
pub(all) struct IFrameStream {
  mut uri : String
  mut bandwidth : Int32?
  mut average_bandwidth : Int32?
  mut codecs : String?
  mut resolution : Resolution?
  mut hdcp_level : String?
  mut video_range : String?
  mut pathway_id : String?
  mut stable_variant_id : String?
  mut extra : Array[String]
}

///|
/// I-frame streams served from `uri`.
pub fn IFrameStream::new(uri : String, bandwidth? : Int32) -> IFrameStream {
  {
    uri,
    bandwidth,
    average_bandwidth: None,
    codecs: None,
    resolution: None,
    hdcp_level: None,
    video_range: None,
    pathway_id: None,
    stable_variant_id: None,
    extra: [],
  }
}

///|
/// A piece of session metadata, `EXT-X-SESSION-DATA` (RFC 8216 §4.3.4.4).
#derive(Eq, @debug.Debug)
pub(all) struct SessionData {
  mut data_id : String
  mut value : String?
  mut uri : String?
  mut language : String?
  mut extra : Array[String]
}

///|
/// The metadata named `data_id`, carried inline as `value` or by `uri`.
pub fn SessionData::new(
  data_id : String,
  value? : String,
  uri? : String,
  language? : String,
) -> SessionData {
  { data_id, value, uri, language, extra: [], }
}

///|
/// A master playlist: which renditions exist and how to reach them
/// (RFC 8216 §4.3.4).
#derive(Eq, @debug.Debug)
pub(all) struct Master {
  mut version : Int32?
  mut independent_segments : Bool
  mut start : Start?
  mut defines : Array[Define]
  mut session_data : Array[SessionData]
  mut session_keys : Array[Key]
  mut renditions : Array[Rendition]
  mut variants : Array[Variant]
  mut i_frame_streams : Array[IFrameStream]
  mut unknown : Array[String]
}

///|
/// An empty master playlist.
pub fn Master::new() -> Master {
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
    unknown: [],
  }
}

///|
/// A playlist, of one kind or the other.
#derive(Eq, @debug.Debug)
pub(all) enum Playlist {
  MasterPlaylist(Master)
  MediaPlaylist(MediaPlaylist)
}

///|
/// Whether this is a master playlist.
pub fn Playlist::is_master(self : Playlist) -> Bool {
  match self {
    MasterPlaylist(_) => true
    MediaPlaylist(_) => false
  }
}

///|
/// The master playlist, when this is one.
pub fn Playlist::master(self : Playlist) -> Master? {
  match self {
    MasterPlaylist(master) => Some(master)
    MediaPlaylist(_) => None
  }
}

///|
/// The media playlist, when this is one.
pub fn Playlist::media(self : Playlist) -> MediaPlaylist? {
  match self {
    MasterPlaylist(_) => None
    MediaPlaylist(media) => Some(media)
  }
}

///|
fn take_rendition(attrs : Attrs) -> Rendition raise PlaylistError {
  let kind = match attrs.find("TYPE") {
    Some(value) => MediaKind::of(value[:])
    None =>
      raise Malformed(at=attrs.line, want="TYPE in #EXT-X-MEDIA", got=attrs.raw)
  }
  let group_id = match attrs.find("GROUP-ID") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="GROUP-ID in #EXT-X-MEDIA",
        got=attrs.raw,
      )
  }
  let name = match attrs.find("NAME") {
    Some(value) => value
    None =>
      raise Malformed(at=attrs.line, want="NAME in #EXT-X-MEDIA", got=attrs.raw)
  }
  {
    kind,
    group_id,
    name,
    uri: attrs.find("URI"),
    language: attrs.find("LANGUAGE"),
    assoc_language: attrs.find("ASSOC-LANGUAGE"),
    characteristics: attrs.find("CHARACTERISTICS"),
    channels: attrs.find("CHANNELS"),
    instream_id: attrs.find("INSTREAM-ID"),
    stable_rendition_id: attrs.find("STABLE-RENDITION-ID"),
    pathway_id: attrs.find("PATHWAY-ID"),
    default: attrs.yes("DEFAULT"),
    autoselect: attrs.yes("AUTOSELECT"),
    forced: attrs.yes("FORCED"),
    extra: leftovers(attrs, [
      "TYPE", "GROUP-ID", "NAME", "URI", "LANGUAGE", "ASSOC-LANGUAGE", "CHARACTERISTICS",
      "CHANNELS", "INSTREAM-ID", "STABLE-RENDITION-ID", "PATHWAY-ID", "DEFAULT",
      "AUTOSELECT", "FORCED",
    ]),
  }
}

///|
fn take_variant(attrs : Attrs) -> Variant raise PlaylistError {
  {
    uri: "",
    bandwidth: attrs.int("BANDWIDTH"),
    average_bandwidth: attrs.int("AVERAGE-BANDWIDTH"),
    codecs: attrs.find("CODECS"),
    resolution: attrs.resolution("RESOLUTION"),
    frame_rate: attrs.double("FRAME-RATE"),
    hdcp_level: attrs.find("HDCP-LEVEL"),
    audio: attrs.find("AUDIO"),
    video: attrs.find("VIDEO"),
    subtitles: attrs.find("SUBTITLES"),
    closed_captions: attrs.find("CLOSED-CAPTIONS"),
    video_range: attrs.find("VIDEO-RANGE"),
    pathway_id: attrs.find("PATHWAY-ID"),
    stable_variant_id: attrs.find("STABLE-VARIANT-ID"),
    extra: leftovers(attrs, [
      "BANDWIDTH", "AVERAGE-BANDWIDTH", "CODECS", "RESOLUTION", "FRAME-RATE", "HDCP-LEVEL",
      "AUDIO", "VIDEO", "SUBTITLES", "CLOSED-CAPTIONS", "VIDEO-RANGE", "PATHWAY-ID",
      "STABLE-VARIANT-ID",
    ]),
  }
}

///|
fn take_i_frame_stream(attrs : Attrs) -> IFrameStream raise PlaylistError {
  let uri = match attrs.find("URI") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="URI in #EXT-X-I-FRAME-STREAM-INF",
        got=attrs.raw,
      )
  }
  {
    uri,
    bandwidth: attrs.int("BANDWIDTH"),
    average_bandwidth: attrs.int("AVERAGE-BANDWIDTH"),
    codecs: attrs.find("CODECS"),
    resolution: attrs.resolution("RESOLUTION"),
    hdcp_level: attrs.find("HDCP-LEVEL"),
    video_range: attrs.find("VIDEO-RANGE"),
    pathway_id: attrs.find("PATHWAY-ID"),
    stable_variant_id: attrs.find("STABLE-VARIANT-ID"),
    extra: leftovers(attrs, [
      "URI", "BANDWIDTH", "AVERAGE-BANDWIDTH", "CODECS", "RESOLUTION", "HDCP-LEVEL",
      "VIDEO-RANGE", "PATHWAY-ID", "STABLE-VARIANT-ID",
    ]),
  }
}
