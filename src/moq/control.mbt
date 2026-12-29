///|
/// IETF MOQT control message types (`draft-ietf-moq-transport`).
#derive(Eq, @debug.Debug)
pub(all) enum ControlMessage {
  ClientSetup(versions~ : Array[UInt64], max_subscribe_id~ : UInt64)
  ServerSetup(selected_version~ : UInt64, max_subscribe_id~ : UInt64)
  Announce(ns~ : TrackNamespace)
  AnnounceOk(ns~ : TrackNamespace)
  Subscribe(
    subscribe_id~ : UInt64,
    track_alias~ : UInt64,
    ns~ : TrackNamespace,
    track_name~ : String,
    priority~ : Int32,
  )
  SubscribeOk(
    subscribe_id~ : UInt64,
    expires~ : UInt64,
    group_order~ : Int32,
    content_exists~ : Bool,
  )
  SubscribeError(subscribe_id~ : UInt64, error_code~ : UInt64, reason~ : String)
  Unsubscribe(subscribe_id~ : UInt64)
  Fetch(
    subscribe_id~ : UInt64,
    ns~ : TrackNamespace,
    track_name~ : String,
    start_group~ : UInt64,
    end_group~ : UInt64,
  )
  TrackStatus(ns~ : TrackNamespace, track_name~ : String)
  Goaway(new_session_uri~ : String)
}

///|
pub fn ControlMessage::encode(self : ControlMessage) -> Bytes {
  let body = @buffer.Buffer()
  let msg_type : UInt64 = match self {
    ClientSetup(versions~, max_subscribe_id~) => {
      write_varint(body, versions.length().to_uint64())
      for v in versions {
        write_varint(body, v)
      }
      write_varint(body, max_subscribe_id)
      0x40UL
    }
    ServerSetup(selected_version~, max_subscribe_id~) => {
      write_varint(body, selected_version)
      write_varint(body, max_subscribe_id)
      0x41UL
    }
    Announce(ns~) => {
      write_namespace(body, ns)
      0x06UL
    }
    AnnounceOk(ns~) => {
      write_namespace(body, ns)
      0x07UL
    }
    Subscribe(subscribe_id~, track_alias~, ns~, track_name~, priority~) => {
      write_varint(body, subscribe_id)
      write_varint(body, track_alias)
      write_namespace(body, ns)
      write_string(body, track_name[:])
      body.write_byte((priority & 0xFF).to_byte())
      0x03UL
    }
    SubscribeOk(subscribe_id~, expires~, group_order~, content_exists~) => {
      write_varint(body, subscribe_id)
      write_varint(body, expires)
      body.write_byte((group_order & 0xFF).to_byte())
      body.write_byte(if content_exists { b'\x01' } else { b'\x00' })
      0x04UL
    }
    SubscribeError(subscribe_id~, error_code~, reason~) => {
      write_varint(body, subscribe_id)
      write_varint(body, error_code)
      write_string(body, reason[:])
      0x05UL
    }
    Unsubscribe(subscribe_id~) => {
      write_varint(body, subscribe_id)
      0x0AUL
    }
    Fetch(subscribe_id~, ns~, track_name~, start_group~, end_group~) => {
      write_varint(body, subscribe_id)
      write_namespace(body, ns)
      write_string(body, track_name[:])
      write_varint(body, start_group)
      write_varint(body, end_group)
      0x16UL
    }
    TrackStatus(ns~, track_name~) => {
      write_namespace(body, ns)
      write_string(body, track_name[:])
      0x0EUL
    }
    Goaway(new_session_uri~) => {
      write_string(body, new_session_uri[:])
      0x10UL
    }
  }
  let out = @buffer.Buffer()
  write_varint(out, msg_type)
  write_varint(out, body.contents().length().to_uint64())
  out.write_bytesview(body.contents())
  out.contents()
}

///|
pub fn ControlMessage::parse_at(
  data : BytesView,
  offset : Int32,
) -> (ControlMessage, Int32) raise @spec.MediaError {
  let (msg_type, p1) = read_varint(data, offset)
  let (len64, p2) = read_varint(data, p1)
  let len = len64.to_int()
  let end = p2 + len
  if end > data.length() {
    raise @spec.MediaError::Truncated(need=len, got=data.length() - p2)
  }
  let body = data[p2:end]
  let msg : ControlMessage = match msg_type {
    0x40UL => {
      let (cnt64, bp0) = read_varint(body, 0)
      let mut bp = bp0
      let versions : Array[UInt64] = []
      for _ in 0..<cnt64.to_int() {
        let (v, next) = read_varint(body, bp)
        versions.push(v)
        bp = next
      }
      let (max_subscribe_id, _) = read_varint(body, bp)
      ClientSetup(versions~, max_subscribe_id~)
    }
    0x41UL => {
      let (selected_version, bp) = read_varint(body, 0)
      let (max_subscribe_id, _) = read_varint(body, bp)
      ServerSetup(selected_version~, max_subscribe_id~)
    }
    0x06UL => {
      let (ns, _) = read_namespace(body, 0)
      Announce(ns~)
    }
    0x07UL => {
      let (ns, _) = read_namespace(body, 0)
      AnnounceOk(ns~)
    }
    0x03UL => {
      let (subscribe_id, bp1) = read_varint(body, 0)
      let (track_alias, bp2) = read_varint(body, bp1)
      let (ns, bp3) = read_namespace(body, bp2)
      let (track_name, bp4) = read_string(body, bp3)
      let priority = body[bp4].to_int()
      Subscribe(subscribe_id~, track_alias~, ns~, track_name~, priority~)
    }
    0x04UL => {
      let (subscribe_id, bp1) = read_varint(body, 0)
      let (expires, bp2) = read_varint(body, bp1)
      let group_order = body[bp2].to_int()
      let content_exists = body[bp2 + 1].to_int() != 0
      SubscribeOk(subscribe_id~, expires~, group_order~, content_exists~)
    }
    0x05UL => {
      let (subscribe_id, bp1) = read_varint(body, 0)
      let (error_code, bp2) = read_varint(body, bp1)
      let (reason, _) = read_string(body, bp2)
      SubscribeError(subscribe_id~, error_code~, reason~)
    }
    0x0AUL => {
      let (subscribe_id, _) = read_varint(body, 0)
      Unsubscribe(subscribe_id~)
    }
    0x16UL => {
      let (subscribe_id, bp1) = read_varint(body, 0)
      let (ns, bp2) = read_namespace(body, bp1)
      let (track_name, bp3) = read_string(body, bp2)
      let (start_group, bp4) = read_varint(body, bp3)
      let (end_group, _) = read_varint(body, bp4)
      Fetch(subscribe_id~, ns~, track_name~, start_group~, end_group~)
    }
    0x0EUL => {
      let (ns, bp1) = read_namespace(body, 0)
      let (track_name, _) = read_string(body, bp1)
      TrackStatus(ns~, track_name~)
    }
    0x10UL => {
      let (new_session_uri, _) = read_string(body, 0)
      Goaway(new_session_uri~)
    }
    _ =>
      raise @spec.MediaError::Unsupported(
        what="unknown MOQT control type \{msg_type}",
      )
  }
  (msg, end)
}
