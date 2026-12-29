///|
test "ogg crc32 matches RFC 3533 / MPEG-2 check vector" {
  // Standard CRC-32/MPEG-2 (poly 0x04C11DB7, non-reflected, init 0, xor 0) of "123456789"
  assert_eq(@ogg.crc32(b"123456789"[:]), 0x89A1897FU)
}

///|
test "ogg crc32 rejects flipped bit" {
  let page = @ogg.OggPage::new(42U, 0U, 0L, b"hello ogg", bos=true)
  let raw = page.encode()
  let (parsed, next) = @ogg.OggPage::parse_at(raw[:], 0)
  assert_eq(next, raw.length())
  assert_eq(parsed.serial, 42U)
  assert_true(parsed.bos)
  assert_eq(parsed.body, b"hello ogg")
  let bad = raw.to_array()
  bad[bad.length() - 1] = (bad[bad.length() - 1].to_int() ^ 1).to_byte()
  let refused = try {
    let _ = @ogg.OggPage::parse_at(Bytes::from_array(bad)[:], 0)
    false
  } catch {
    @spec.MediaError::Checksum(..) => true
    _ => false
  }
  assert_true(refused)
}

///|
test "ogg multi-page large packet roundtrip" {
  let big = Array::make(140000, b'\x5A')
  big[0] = b'\x11'
  big[139999] = b'\x99'
  let payload = Bytes::from_array(big)
  let mux = @ogg.OggMuxer::new(serial=7U)
  let info = @spec.TrackInfo::new(
    7,
    @spec.TrackKind::Audio,
    @spec.CodecId::Opus,
    @spec.TimeBase::hz(48000L),
  )
  let tid = @spec.Muxer::add_track(mux, info)
  let bytes = @buffer.Buffer()
  bytes.write_bytesview(@spec.Muxer::write_header(mux))
  bytes.write_bytesview(
    @spec.Muxer::write_packet(
      mux,
      @spec.MediaPacket::new(tid, 960L, 960L, 960L, true, payload),
    ),
  )
  let demux = @ogg.OggDemuxer::new()
  let events = @spec.Demuxer::push(demux, bytes.contents()[:])
  let pkts : Array[Bytes] = []
  for ev in events {
    match ev {
      @spec.DemuxEvent::Packet(p) => pkts.push(p.data)
      _ => ()
    }
  }
  assert_eq(pkts.length(), 2)
  assert_eq(pkts[1].length(), 140000)
  assert_eq(pkts[1], payload)
}

///|
test "opus tags roundtrip" {
  let tags : @ogg.OpusTags = { vendor: "moonmedia", comments: ["TITLE=demo"], }
  assert_eq(@ogg.OpusTags::parse(tags.encode()[:]), tags)
}
