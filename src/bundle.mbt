///|
/// Unified multi-protocol output produced from any `&@spec.Demuxer`.
#derive(Eq, @debug.Debug)
pub(all) struct Bundle {
  cmaf_init : Bytes
  segments : Array[Bytes]
  hls : String
  dash : String
  moq_objects : Array[@moq.MoqObject]
}

///|
/// Package media chunks from any open `&@spec.Demuxer` into CMAF segments,
/// an HLS/LL-HLS playlist, a DASH/LL-DASH MPD manifest, and MOQT objects.
pub fn package_demuxer(
  demuxer : &@spec.Demuxer,
  chunks : Array[BytesView],
  target_seconds~ : Double = 2.0,
  track_alias~ : UInt64 = 1UL,
) -> Bundle raise @spec.MediaError {
  let packets : Array[@spec.MediaPacket] = []
  for chunk in chunks {
    for ev in demuxer.push(chunk) {
      match ev {
        @spec.DemuxEvent::Packet(p) => packets.push(p)
        _ => ()
      }
    }
  }
  for ev in demuxer.finish() {
    match ev {
      @spec.DemuxEvent::Packet(p) => packets.push(p)
      _ => ()
    }
  }
  let tracks = demuxer.tracks()
  let mux = @mp4.Mp4Muxer::new()
  for t in tracks {
    let _ = @spec.Muxer::add_track(mux, t)
  }
  let cmaf_init = @spec.Muxer::write_header(mux)
  let segments : Array[Bytes] = []
  let moq_pack = @moq.MoqPackager::new(track_alias)
  let moq_objects : Array[@moq.MoqObject] = []
  let mut cur = @buffer.Buffer()
  let mut cur_has = false
  for p in packets {
    moq_objects.push(moq_pack.push_packet(p))
    if p.sync && cur_has {
      segments.push(cur.contents())
      cur = @buffer.Buffer()
      cur_has = false
    }
    cur.write_bytesview(@spec.Muxer::write_packet(mux, p))
    cur_has = true
  }
  if cur_has {
    segments.push(cur.contents())
  }
  // Build HLS/LL-HLS playlist
  let target_int = if target_seconds < 1.0 {
    1
  } else {
    target_seconds.to_int()
  }
  let media_pl = @m3u8.MediaPlaylist::new(target_int)
  media_pl.version = Some(9)
  media_pl.independent_segments = true
  media_pl.end_list = true
  for i in 0..<segments.length() {
    let seg = @m3u8.Segment::new("seg_\{i}.m4s", target_seconds)
    if i == 0 {
      seg.map = Some(@m3u8.InitSection::new("init.mp4"))
    }
    media_pl.segments.push(seg)
  }
  let hls = media_pl.encode()
  // Build DASH/LL-DASH MPD manifest
  let manifest = @mpd.Manifest::new(kind=@mpd.Kind::Static)
  manifest.duration = Some(segments.length().to_double() * target_seconds)
  let period = @mpd.Period::new(id="0", start=0.0)
  for t in tracks {
    let ct = match t.kind {
      @spec.TrackKind::Video => "video"
      @spec.TrackKind::Audio => "audio"
      @spec.TrackKind::Subtitle => "text"
      @spec.TrackKind::Data => "application"
    }
    let set = @mpd.AdaptationSet::new(
      content_type=ct,
      mime_type=if t.kind == @spec.TrackKind::Audio {
        "audio/mp4"
      } else {
        "video/mp4"
      },
    )
    let rep = @mpd.Representation::new("r\{t.id}", bandwidth=500000)
    rep.codecs = Some(@codec.rfc6381_of(t.codec))
    let tmpl = @mpd.Template::new()
    tmpl.initialization = Some("init.mp4")
    tmpl.media = Some("seg_$Number$.m4s")
    tmpl.timescale = Some(1000L)
    tmpl.duration = Some((target_seconds * 1000.0).to_int64())
    rep.template = Some(tmpl)
    set.representations.push(rep)
    period.adaptations.push(set)
  }
  manifest.periods.push(period)
  let dash = manifest.encode()
  { cmaf_init, segments, hls, dash, moq_objects, }
}

///|
/// When a sample plays, in microseconds.
fn micros(dts : Int64, timescale : Int64) -> Int64 {
  if timescale <= 0L {
    0L
  } else {
    dts * 1_000_000L / timescale
  }
}
