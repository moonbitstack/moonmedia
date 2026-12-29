///|
/// Unified codec identifier across containers, manifests, and transport.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CodecId {
  H264
  H265
  Av1
  Vp8
  Vp9
  Aac
  Opus
  Flac
  Ac3
  Eac3
  Mp3
  WebVtt
  Ttml
  Scte35
  Custom(String)
}

///|
pub fn CodecId::is_video(self : CodecId) -> Bool {
  match self {
    H264 | H265 | Av1 | Vp8 | Vp9 => true
    _ => false
  }
}

///|
pub fn CodecId::is_audio(self : CodecId) -> Bool {
  match self {
    Aac | Opus | Flac | Ac3 | Eac3 | Mp3 => true
    _ => false
  }
}

///|
pub fn CodecId::is_text(self : CodecId) -> Bool {
  match self {
    WebVtt | Ttml => true
    _ => false
  }
}

///|
pub fn CodecId::name(self : CodecId) -> String {
  match self {
    H264 => "avc1"
    H265 => "hvc1"
    Av1 => "av01"
    Vp8 => "vp08"
    Vp9 => "vp09"
    Aac => "mp4a"
    Opus => "opus"
    Flac => "fLaC"
    Ac3 => "ac-3"
    Eac3 => "ec-3"
    Mp3 => "mp3"
    WebVtt => "wvtt"
    Ttml => "stpp"
    Scte35 => "scte35"
    Custom(s) => s
  }
}

///|
pub impl Show for CodecId with fn output(self, logger) {
  logger.write_string(self.name())
}

///|
/// Exact rational timebase (`num / den` seconds per tick).
#derive(Eq, @debug.Debug)
pub(all) struct TimeBase {
  num : Int64
  den : Int64
}

///|
pub fn TimeBase::new(num : Int64, den : Int64) -> TimeBase raise MediaError {
  if num <= 0L || den <= 0L {
    raise MediaError::Invalid(why="timebase num and den must be positive")
  }
  { num, den, }
}

///|
pub fn TimeBase::hz(rate : Int64) -> TimeBase {
  { num: 1L, den: if rate > 0L { rate } else { 1L }, }
}

///|
pub let tb_90khz : TimeBase = { num: 1L, den: 90000L, }

///|
pub let tb_1khz : TimeBase = { num: 1L, den: 1000L, }

///|
pub let tb_ns : TimeBase = { num: 1L, den: 1000000000L, }

///|
/// Rescale a timestamp from `self` timebase to `target` using 128-bit style
/// integer arithmetic via BigInt to avoid intermediate 64-bit overflow.
pub fn TimeBase::rescale(
  self : TimeBase,
  value : Int64,
  target : TimeBase,
) -> Int64 raise MediaError {
  if self.num <= 0L || self.den <= 0L || target.num <= 0L || target.den <= 0L {
    raise MediaError::Invalid(why="non-positive timebase in rescale")
  }
  if self == target {
    return value
  }
  let num = BigInt::from_int64(value) *
    BigInt::from_int64(self.num) *
    BigInt::from_int64(target.den)
  let den = BigInt::from_int64(self.den) * BigInt::from_int64(target.num)
  let q = num / den
  let min_v = BigInt::from_int64(-9223372036854775808L)
  let max_v = BigInt::from_int64(9223372036854775807L)
  if q < min_v || q > max_v {
    raise MediaError::Invalid(why="rescaled timestamp overflows Int64")
  }
  q.to_int64()
}

///|
/// Convert a timestamp in this timebase to seconds.
pub fn TimeBase::to_seconds(self : TimeBase, value : Int64) -> Double {
  value.to_double() * self.num.to_double() / self.den.to_double()
}

///|
/// Convert seconds to a rounded timestamp in this timebase.
pub fn TimeBase::from_seconds(self : TimeBase, secs : Double) -> Int64 {
  (secs * self.den.to_double() / self.num.to_double()).to_int64()
}

///|
/// Track kind classification.
#derive(Eq, @debug.Debug)
pub(all) enum TrackKind {
  Video
  Audio
  Subtitle
  Data
}

///|
/// Normalized track description emitted by demuxers and consumed by muxers.
#derive(Eq, @debug.Debug)
pub(all) struct TrackInfo {
  id : Int32
  kind : TrackKind
  codec : CodecId
  timebase : TimeBase
  width : Int32
  height : Int32
  sample_rate : Int32
  channels : Int32
  language : String
  extra : Bytes
}

///|
pub fn TrackInfo::new(
  id : Int32,
  kind : TrackKind,
  codec : CodecId,
  timebase : TimeBase,
  width~ : Int32 = 0,
  height~ : Int32 = 0,
  sample_rate~ : Int32 = 0,
  channels~ : Int32 = 0,
  language~ : String = "und",
  extra~ : Bytes = Bytes::make(0, b'\x00'),
) -> TrackInfo {
  {
    id,
    kind,
    codec,
    timebase,
    width,
    height,
    sample_rate,
    channels,
    language,
    extra,
  }
}

///|
/// Normalized compressed media sample passing between demuxers and muxers.
#derive(Eq, @debug.Debug)
pub(all) struct MediaPacket {
  track_id : Int32
  pts : Int64
  dts : Int64
  duration : Int64
  sync : Bool
  data : Bytes
}

///|
pub fn MediaPacket::new(
  track_id : Int32,
  pts : Int64,
  dts : Int64,
  duration : Int64,
  sync : Bool,
  data : Bytes,
) -> MediaPacket {
  { track_id, pts, dts, duration, sync, data, }
}

///|
/// Event emitted by streaming demuxers.
#derive(Eq, @debug.Debug)
pub(all) enum DemuxEvent {
  Track(TrackInfo)
  Packet(MediaPacket)
  EndOfStream
}

///|
/// Unified error type across media containers and packagers.
#derive(Eq, @debug.Debug)
pub(all) suberror MediaError {
  Invalid(why~ : String)
  Unsupported(what~ : String)
  Truncated(need~ : Int32, got~ : Int32)
  Checksum(expected~ : UInt32, got~ : UInt32)
  LimitExceeded(name~ : String, limit~ : Int32, got~ : Int32)
}

///|
pub impl Show for MediaError with fn output(self, logger) {
  match self {
    Invalid(why~) => logger.write_string("invalid media: " + why)
    Unsupported(what~) => logger.write_string("unsupported media: " + what)
    Truncated(need~, got~) =>
      logger.write_string("truncated media: need \{need}, got \{got}")
    Checksum(expected~, got~) =>
      logger.write_string("checksum mismatch: expected \{expected}, got \{got}")
    LimitExceeded(name~, limit~, got~) =>
      logger.write_string("limit exceeded: \{name} got \{got} > limit \{limit}")
  }
}

///|
pub impl @moonward.ErrorClassified for MediaError with fn error_class(self) {
  match self {
    LimitExceeded(..) => @moonward.ErrorClass::Exceeded
    Invalid(..) | Unsupported(..) | Truncated(..) | Checksum(..) =>
      @moonward.ErrorClass::Refused
  }
}

///|
/// Convenience type alias for rational numbers.
pub type Rational = TimeBase
