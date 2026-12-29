///|
/// Open container demuxer contract for both built-in and third-party formats.
pub(open) trait Demuxer {
  fn tracks(Self) -> Array[TrackInfo]
  fn push(Self, BytesView) -> Array[DemuxEvent] raise MediaError
  fn finish(Self) -> Array[DemuxEvent] raise MediaError
}

///|
/// Open container muxer contract for both built-in and third-party formats.
pub(open) trait Muxer {
  fn add_track(Self, TrackInfo) -> Int32 raise MediaError
  fn write_header(Self) -> Bytes raise MediaError
  fn write_packet(Self, MediaPacket) -> Bytes raise MediaError
  fn finish(Self) -> Bytes raise MediaError
}
