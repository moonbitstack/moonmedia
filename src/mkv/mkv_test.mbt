///|
test "ebml vint roundtrip" {
  let buf = @buffer.Buffer()
  @mkv.write_size(buf, 0UL)
  @mkv.write_size(buf, 126UL)
  @mkv.write_size(buf, 127UL)
  @mkv.write_size(buf, 16382UL)
  @mkv.write_size(buf, 1000000UL)
  let b = buf.contents()
  let mut pos = 0
  let expected : Array[UInt64] = [0UL, 126UL, 127UL, 16382UL, 1000000UL]
  for exp in expected {
    let v = @mkv.read_size(b[:], pos)
    assert_eq(v.value, exp)
    assert_true(!v.unknown)
    pos += v.width
  }
}

///|
test "mkv mux demux roundtrip" {
  let mux = @mkv.MkvMuxer::new(doctype="webm")
  let info = @spec.TrackInfo::new(
    1,
    @spec.TrackKind::Video,
    @spec.CodecId::Vp9,
    @spec.tb_1khz,
    width=1280,
    height=720,
  )
  let tid = @spec.Muxer::add_track(mux, info)
  let stream = @buffer.Buffer()
  stream.write_bytesview(@spec.Muxer::write_header(mux))
  stream.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 0L, 0L, 33L, true, b"\xAA\xBB\xCC"),
    ),
  )
  stream.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 33L, 33L, 33L, false, b"\xDD\xEE"),
    ),
  )
  let demux = @mkv.MkvDemuxer::new()
  let events = @spec.Demuxer::push(demux, stream.contents()[:])
  assert_eq(@spec.Demuxer::tracks(demux).length(), 1)
  assert_eq(@spec.Demuxer::tracks(demux)[0].codec, @spec.CodecId::Vp9)
  assert_eq(@spec.Demuxer::tracks(demux)[0].width, 1280)
  let pkts : Array[@spec.MediaPacket] = []
  for ev in events {
    match ev {
      @spec.DemuxEvent::Packet(p) => pkts.push(p)
      _ => ()
    }
  }
  assert_eq(pkts.length(), 2)
  assert_eq(pkts[0].data, b"\xAA\xBB\xCC")
  assert_true(pkts[0].sync)
  assert_eq(pkts[1].pts, 33L)
  assert_true(!pkts[1].sync)
}

///|
test "mkv fixed and xiph lacing" {
  let fixed_buf = b"\x02\x01\x02\x03\x04\x05\x06"
  let f = @mkv.split_lacing(fixed_buf[:], 2)
  assert_eq(f, [b"\x01\x02", b"\x03\x04", b"\x05\x06"])
  let xiph_buf = b"\x01\x01\xAA\xBB\xCC"
  let x = @mkv.split_lacing(xiph_buf[:], 1)
  assert_eq(x, [b"\xAA", b"\xBB\xCC"])
}
