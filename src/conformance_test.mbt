// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "conformance: cross-container MP4 -> fMP4 -> HLS/DASH/TS/RTMP streaming invariants" {
  // Progressive 64x64 AVC MP4 fixture (8 frames, keyframes at 0 and 4)
  let packed =
    #|AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAJqbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAA
    #|B9AAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAA
    #|AAAAAAAAAAAAAAAAAAAAAgAAAfZ0cmFrAAAAXHRraGQAAAAHAAAAAAAAAAAAAAABAAAAAAAAB9AAAAAAAAAAAAAA
    #|AAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAEAAAABAAAAAAAGSbWRpYQAAACBtZGhk
    #|AAAAAAAAAAAAAAAAAAAyAAAAB9BVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRs
    #|ZXIAAAABPW1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAASFzdGJsAAAAhXN0c2QAAAAAAAAAAQAAAHVhdmMxAAAA
    #|AAAAAAEAAAAAAAAAAAAAAAAAAAAAAEAAQABIAAAASAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
    #|AAAAAAAAGP//AAAAH2F2Y0MBQsAK/+EACWdCwArZAPA8AQAEaM48gAAAABhzdHRzAAAAAAAAAAEAAAAIAAAMgAAA
    #|ABxzdHNjAAAAAAAAAAEAAAABAAAACAAAAAEAAAA0c3RzegAAAAAAAAAAAAAACAAAAAUAAAAFAAAABQAAAAUAAAAF
    #|AAAABQAAAAUAAAAFAAAAGHN0c3MAAAAAAAAAAgAAAAEAAAAFAAAAFHN0Y28AAAAAAAAAAQAAApIAAAAwbWRhdAAA
    #|AAFlAAAAAUEAAAABQQAAAAFBAAAAAWUAAAABQQAAAAFBAAAAAUE=
  let movie = @base64.decode(packed, whitespace=true)
  let file = @mp4.Mp4::parse(movie)
  assert_eq(file.encode(), movie)

  // fMP4 Packager + HLS media & master playlists
  let pkg = @moonmedia.Packager::new(file, target_duration=0.5)
  assert_eq(pkg.segments().length(), 2)
  assert_eq(pkg.duration(), 2.0)
  let init = @mp4.Mp4::parse(pkg.init_segment())
  assert_eq(init.boxes.map(fn(b) { b.type_ }), ["ftyp", "moov"])
  let hls_text = pkg.media_playlist().encode()
  let hls_back = @m3u8.Playlist::parse(hls_text).media().unwrap()
  assert_eq(hls_back.segments.length(), 2)
  assert_eq(hls_back.end_list, true)
  let master = pkg.master_playlist(uri="index.m3u8")
  assert_eq(master.variants[0].codecs, Some("avc1.42c00a"))

  // DASH MPD template addressing matching the 2 packaged segments
  let manifest = @mpd.Manifest::new(kind=@mpd.Kind::Static)
  manifest.duration = Some(pkg.duration())
  let period = @mpd.Period::new(id="1", start=0.0)
  let adapt = @mpd.AdaptationSet::new(
    content_type="video",
    mime_type="video/mp4",
  )
  let tmpl = @mpd.Template::new()
  tmpl.timescale = Some(1000L)
  tmpl.duration = Some(1000L)
  tmpl.start_number = Some(0L)
  tmpl.initialization = Some("init.mp4")
  tmpl.media = Some("segment-$Number%05d$.m4s")
  adapt.template = Some(tmpl)
  adapt.representations.push(@mpd.Representation::new("v0", bandwidth=1440))
  period.adaptations.push(adapt)
  manifest.periods.push(period)
  let xml = manifest.encode()
  let parsed_mpd = @mpd.Manifest::parse(xml)
  assert_eq(parsed_mpd.periods.length(), 1)
  assert_eq(
    tmpl.segment_url(number=0L, representation_id="v0"),
    "segment-00000.m4s",
  )
  assert_eq(tmpl.count(pkg.duration()), 2)

  // MPEG-TS PAT + PMT + PES roundtrip
  let pat = @ts.Pat::new(transport_stream=1, programs=[
    @ts.Program::new(1, 0x1000),
  ])
  let pat_pkt = pat.section().packets(@ts.pat_pid)[0]
  let pat_raw = pat_pkt.encode()
  assert_eq(pat_raw.length(), 188)
  let pat_back = @ts.Pat::of(
    @ts.sections(@ts.parse(pat_raw[:]), @ts.pat_pid)[0],
  )
  assert_eq(pat_back.programs[0].pid, 0x1000)
  let pes = @ts.Pes::new(0xE0, b"\x00\x00\x00\x01\x65", pts=90000L)
  assert_eq(pes.pts(), Some(90000L))

  // RTMP publish session handshake + connect + publish + media ingest
  let session = @rtmp.Session::new()
  let s012 = session.push(@rtmp.client_start(0)[:])
  assert_eq(s012.length(), 1)
  ignore(session.push(@rtmp.client_finish(s012[0][:])[:]))
  let writer = @rtmp.ChunkWriter::new()
  let connect = @rtmp.Message::new(
    @rtmp.msg_command,
    0,
    @rtmp.encode_all([
      @rtmp.Amf0::String("connect"),
      @rtmp.Amf0::Number(1.0),
      @rtmp.Amf0::Object([("app", @rtmp.Amf0::String("live"))]),
    ]),
  )
  ignore(session.push(writer.write(connect)[:]))
  assert_eq(session.app(), "live")
  let publish = @rtmp.Message::new(
    @rtmp.msg_command,
    1,
    @rtmp.encode_all([
      @rtmp.Amf0::String("publish"),
      @rtmp.Amf0::Number(2.0),
      @rtmp.Amf0::Null,
      @rtmp.Amf0::String("stream0"),
      @rtmp.Amf0::String("live"),
    ]),
  )
  ignore(session.push(writer.write(publish)[:]))
  assert_eq(session.stream_name(), "stream0")
  let video = @rtmp.Message::new(@rtmp.msg_video, 1, b"\x17\x00\x00")
  ignore(session.push(writer.write(video)[:]))
  assert_eq(session.take_media().length(), 1)
}
