///|
struct BigSource {
  total : Int64
  ftyp : Bytes
  moov_offset : Int64
  moov : Bytes
}

///|
impl @slice.ByteSource for BigSource with fn length(self) {
  self.total
}

///|
impl @slice.ByteSource for BigSource with fn read_at(self, offset, dst) {
  let n = dst.length()
  for i in 0..<n {
    let at = offset + i.to_int64()
    let b = if at < self.ftyp.length().to_int64() {
      self.ftyp[at.to_int()]
    } else if at >= self.moov_offset &&
      at < self.moov_offset + self.moov.length().to_int64() {
      self.moov[(at - self.moov_offset).to_int()]
    } else {
      b'\x00'
    }
    dst[i] = b
  }
  n
}

///|
test "package_demuxer unified mkv to cmaf hls dash moq" {
  let mux = @mkv.MkvMuxer::new(doctype="webm")
  let v = @spec.TrackInfo::new(
    1,
    @spec.TrackKind::Video,
    @spec.CodecId::Av1,
    @spec.tb_1khz,
    width=1920,
    height=1080,
  )
  let tid = @spec.Muxer::add_track(mux, v)
  let buf = @buffer.Buffer()
  buf.write_bytesview(@spec.Muxer::write_header(mux))
  buf.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 0L, 0L, 1000L, true, b"frame0"),
    ),
  )
  buf.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 1000L, 1000L, 1000L, false, b"frame1"),
    ),
  )
  buf.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 2000L, 2000L, 1000L, true, b"frame2"),
    ),
  )
  let demux = @mkv.MkvDemuxer::new()
  let bundle = @moonmedia.package_demuxer(
    demux,
    [buf.contents()[:]],
    target_seconds=2.0,
  )
  assert_true(bundle.cmaf_init.length() > 8)
  assert_eq(bundle.segments.length(), 2)
  assert_true(bundle.hls.contains("#EXT-X-MAP"))
  assert_true(bundle.dash.contains("av01.0.04M.08"))
  assert_eq(bundle.moq_objects.length(), 3)
  assert_eq(bundle.moq_objects[0].group_id, 0UL)
  assert_eq(bundle.moq_objects[2].group_id, 1UL)
}

///|
test "ts demuxer and muxer roundtrip" {
  let mux = @ts.TsMuxer::new()
  let tid = @spec.Muxer::add_track(
    mux,
    @spec.TrackInfo::new(
      0x101,
      @spec.TrackKind::Video,
      @spec.CodecId::H264,
      @spec.tb_90khz,
    ),
  )
  let buf = @buffer.Buffer()
  buf.write_bytesview(@spec.Muxer::write_header(mux))
  buf.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 90000L, 90000L, 3000L, true, b"h264idr"),
    ),
  )
  let demux = @ts.TsDemuxer::new()
  let events = @spec.Demuxer::push(demux, buf.contents()[:])
  let end = @spec.Demuxer::finish(demux)
  let mut got_pkt = false
  for ev in events {
    match ev {
      @spec.DemuxEvent::Packet(p) => {
        assert_eq(p.pts, 90000L)
        assert_eq(p.data, b"h264idr")
        got_pkt = true
      }
      _ => ()
    }
  }
  for ev in end {
    match ev {
      @spec.DemuxEvent::Packet(p) => {
        assert_eq(p.pts, 90000L)
        assert_eq(p.data, b"h264idr")
        got_pkt = true
      }
      _ => ()
    }
  }
  assert_true(got_pkt)
}

///|
test "enhanced rtmp v2 flv headers roundtrip" {
  let hdr : @rtmp.FlvHeader = { has_audio: true, has_video: true, }
  let (parsed_hdr, next) = @rtmp.FlvHeader::parse(hdr.encode()[:])
  assert_eq(parsed_hdr, hdr)
  assert_eq(next, 13)
  let exv : @rtmp.ExVideoHeader = {
    frame_type: 1,
    packet_type: @rtmp.ExPacketType::CodedFrames,
    fourcc: "av01",
    track_id: Some(2),
    composition_time: 66,
    payload: b"\x01\x02\x03",
  }
  assert_eq(@rtmp.ExVideoHeader::parse(exv.encode()[:]), exv)
  assert_eq(@rtmp.fourcc_to_codec("hvc1"), @spec.CodecId::H265)
  assert_eq(@rtmp.fourcc_to_codec("Opus"), @spec.CodecId::Opus)
  let exa : @rtmp.ExAudioHeader = {
    packet_type: @rtmp.ExPacketType::SequenceStart,
    fourcc: "Opus",
    payload: b"OpusHead",
  }
  assert_eq(@rtmp.ExAudioHeader::parse(exa.encode()[:]), exa)
}

///|
test "hls define substitution and skip delta playlist" {
  let d = [@m3u8.Define::new("BASE", "https://cdn.example/v1")]
  assert_eq(
    @m3u8.substitute_defines("{$BASE}/seg0.m4s"[:], d),
    "https://cdn.example/v1/seg0.m4s",
  )
  let pl = @m3u8.MediaPlaylist::new(2)
  pl.segments.push(@m3u8.Segment::new("s0.m4s", 2.0))
  pl.segments.push(@m3u8.Segment::new("s1.m4s", 2.0))
  pl.segments.push(@m3u8.Segment::new("s2.m4s", 2.0))
  let delta = pl.delta(2)
  assert_eq(delta.skip, Some(2))
  assert_eq(delta.segments.length(), 1)
  assert_true(delta.encode().contains("#EXT-X-SKIP:SKIPPED-SEGMENTS=2"))
}

///|
test "ll-dash service description latency eventstream utctiming" {
  let xml =
    #|<?xml version="1.0" encoding="utf-8"?>
    #|<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="dynamic" minBufferTime="PT1S">
    #|  <ServiceDescription id="1">
    #|    <Latency target="2000" min="1500" max="3000" referenceId="1"/>
    #|  </ServiceDescription>
    #|  <UTCTiming schemeIdUri="urn:mpeg:dash:utc:http-iso:2014" value="https://time.example"/>
    #|  <Period id="0">
    #|    <EventStream schemeIdUri="urn:scte:scte35:2014:xml+bin" timescale="90000">
    #|      <Event presentationTime="90000" duration="270000" id="42"/>
    #|    </EventStream>
    #|    <AdaptationSet contentType="video" mimeType="video/mp4">
    #|      <SegmentTemplate availabilityTimeOffset="1.5" availabilityTimeComplete="false" initialization="init.mp4" media="seg_$Number$.m4s"/>
    #|      <Representation id="v1" bandwidth="1000000"/>
    #|    </AdaptationSet>
    #|  </Period>
    #|</MPD>
  let m = @mpd.Manifest::parse(xml[:])
  assert_eq(m.service_descriptions.length(), 1)
  assert_eq(m.service_descriptions[0].latency.unwrap().target_ms, Some(2000L))
  assert_eq(m.utc_timings.length(), 1)
  assert_eq(m.periods[0].event_streams.length(), 1)
  let tmpl = m.periods[0].adaptations[0].template.unwrap()
  assert_eq(tmpl.availability_time_offset, Some(1.5))
  assert_eq(tmpl.availability_time_complete, Some(false))
  let out = m.encode()
  assert_true(out.contains("ServiceDescription"))
  assert_true(out.contains("Latency"))
  assert_true(out.contains("UTCTiming"))
  assert_true(out.contains("EventStream"))
}

///|
test "cmaf emsg prft mfra and cenc boxes roundtrip" {
  let emsg : @mp4.Emsg = {
    version: 1,
    scheme_id_uri: "urn:scte:scte35:2013:bin",
    value: "",
    timescale: 90000U,
    presentation_time: 180000UL,
    presentation_time_delta: 0U,
    event_duration: 90000U,
    id: 7U,
    message_data: b"\xFC\x30",
  }
  let eboxes = @mp4.parse(emsg.encode()[:])
  assert_eq(@mp4.Emsg::parse(eboxes[0]), emsg)
  let prft : @mp4.Prft = {
    reference_track_id: 1U,
    ntp_timestamp: 123456UL,
    media_time: 90000UL,
  }
  assert_eq(@mp4.Prft::parse(@mp4.parse(prft.encode()[:])[0]), prft)
  let kid = Bytes::make(16, b'\x11')
  let pssh : @mp4.Pssh = {
    version: 1,
    system_id: Bytes::make(16, b'\x22'),
    key_ids: [kid],
    data: b"\x01\x02",
  }
  assert_eq(@mp4.Pssh::parse(@mp4.parse(pssh.encode()[:])[0]), pssh)
  let schm : @mp4.Schm = { scheme_type: "cenc", scheme_version: 0x00010000U, }
  assert_eq(@mp4.Schm::parse(@mp4.parse(schm.encode()[:])[0]), schm)
  let tenc : @mp4.Tenc = {
    default_crypt_byte_block: 1,
    default_skip_byte_block: 9,
    default_is_protected: 1,
    default_per_sample_iv_size: 8,
    default_kid: kid,
    default_constant_iv: Bytes::make(0, 0),
  }
  assert_eq(@mp4.Tenc::parse(@mp4.parse(tenc.encode()[:])[0]), tenc)
  let mfra = @mp4.encode_mfra([
    {
      track_id: 1U,
      entries: [
        {
          time: 0UL,
          moof_offset: 64UL,
          traf_number: 1,
          trun_number: 1,
          sample_number: 1,
        },
      ],
    },
  ])
  assert_eq(@mp4.parse(mfra[:])[0].type_, "mfra")
}

///|
test "mp4 reader opens 5 GiB virtual ByteSource" {
  let ftyp = @mp4.ftyp("isom", ["isom", "iso6"]).encode()
  let moov = @mp4.Box::children("moov", [@mp4.mfhd(1)]).encode()
  let total = 5368709120L // 5 GiB
  let moov_offset = total - moov.length().to_int64()
  let src : BigSource = { total, ftyp, moov_offset, moov, }
  let r = @mp4.Mp4Reader::open(src)
  assert_eq(r.length, total)
  assert_true(r.read_box("ftyp") != None)
}
