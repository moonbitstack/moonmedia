///|
test "moq varint roundtrip" {
  let buf = @buffer.Buffer()
  let vals : Array[UInt64] = [0UL, 63UL, 64UL, 16383UL, 16384UL, 1000000000UL]
  for v in vals {
    @moq.write_varint(buf, v)
  }
  let raw = buf.contents()
  let mut pos = 0
  for expected in vals {
    let (got, next) = @moq.read_varint(raw[:], pos)
    assert_eq(got, expected)
    pos = next
  }
}

///|
test "moq control messages roundtrip" {
  let ns = @moq.TrackNamespace::new(["live", "demo"])
  let msgs : Array[@moq.ControlMessage] = [
    @moq.ClientSetup(versions=[0xFF000007UL], max_subscribe_id=100UL),
    @moq.ServerSetup(selected_version=0xFF000007UL, max_subscribe_id=100UL),
    @moq.Announce(ns~),
    @moq.AnnounceOk(ns~),
    @moq.Subscribe(
      subscribe_id=1UL,
      track_alias=2UL,
      ns~,
      track_name="video",
      priority=64,
    ),
    @moq.SubscribeOk(
      subscribe_id=1UL,
      expires=0UL,
      group_order=2,
      content_exists=true,
    ),
    @moq.Fetch(
      subscribe_id=3UL,
      ns~,
      track_name="video",
      start_group=10UL,
      end_group=12UL,
    ),
    @moq.Goaway(new_session_uri="https://relay.example/moq"),
  ]
  for m in msgs {
    let (dec, next) = @moq.ControlMessage::parse_at(m.encode()[:], 0)
    assert_eq(dec, m)
    assert_eq(next, m.encode().length())
  }
}

///|
test "moq datagram and keyframe group mapping" {
  let pack = @moq.MoqPackager::new(9UL, publisher_priority=32)
  let o1 = pack.push_packet(
    @spec.MediaPacket::new(1, 0L, 0L, 33L, true, b"idr1"),
  )
  let o2 = pack.push_packet(
    @spec.MediaPacket::new(1, 33L, 33L, 33L, false, b"p1"),
  )
  let o3 = pack.push_packet(
    @spec.MediaPacket::new(1, 66L, 66L, 33L, true, b"idr2"),
  )
  assert_eq((o1.group_id, o1.object_id), (0UL, 0UL))
  assert_eq((o2.group_id, o2.object_id), (0UL, 1UL))
  assert_eq((o3.group_id, o3.object_id), (1UL, 0UL))
  assert_eq(@moq.MoqObject::parse_datagram(o3.encode_datagram()[:]), o3)
}
