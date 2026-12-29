///|
/// Five-dimensional MOQT object address.
#derive(Eq, @debug.Debug)
pub(all) struct ObjectAddress {
  ns : TrackNamespace
  track_name : String
  group_id : UInt64
  subgroup_id : UInt64
  object_id : UInt64
}

///|
/// MOQT media object carried over a QUIC datagram or subgroup stream.
#derive(Eq, @debug.Debug)
pub(all) struct MoqObject {
  track_alias : UInt64
  group_id : UInt64
  subgroup_id : UInt64
  object_id : UInt64
  publisher_priority : Int32
  payload : Bytes
}

///|
/// Encode a single MOQT Object Datagram (`type = 0x01`).
pub fn MoqObject::encode_datagram(self : MoqObject) -> Bytes {
  let out = @buffer.Buffer()
  write_varint(out, 0x01UL)
  write_varint(out, self.track_alias)
  write_varint(out, self.group_id)
  write_varint(out, self.object_id)
  out.write_byte((self.publisher_priority & 0xFF).to_byte())
  out.write_bytesview(self.payload)
  out.contents()
}

///|
pub fn MoqObject::parse_datagram(
  data : BytesView,
) -> MoqObject raise @spec.MediaError {
  let (kind, p1) = read_varint(data, 0)
  if kind != 0x01UL {
    raise @spec.MediaError::Invalid(why="expected MOQT datagram type 0x01")
  }
  let (track_alias, p2) = read_varint(data, p1)
  let (group_id, p3) = read_varint(data, p2)
  let (object_id, p4) = read_varint(data, p3)
  if p4 >= data.length() {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let publisher_priority = data[p4].to_int()
  {
    track_alias,
    group_id,
    subgroup_id: 0UL,
    object_id,
    publisher_priority,
    payload: data[p4 + 1:].to_owned(),
  }
}

///|
/// Encode a MOQT Subgroup unidirectional stream header (`type = 0x04`).
pub fn encode_subgroup_header(
  track_alias : UInt64,
  group_id : UInt64,
  subgroup_id : UInt64,
  publisher_priority : Int32,
) -> Bytes {
  let out = @buffer.Buffer()
  write_varint(out, 0x04UL)
  write_varint(out, track_alias)
  write_varint(out, group_id)
  write_varint(out, subgroup_id)
  out.write_byte((publisher_priority & 0xFF).to_byte())
  out.contents()
}

///|
/// Encode one object entry inside a Subgroup stream (`object_id + len + payload`).
pub fn encode_subgroup_object(object_id : UInt64, payload : BytesView) -> Bytes {
  let out = @buffer.Buffer()
  write_varint(out, object_id)
  write_bytes(out, payload)
  out.contents()
}

///|
/// Stateful CMAF/LOC-to-MOQT packager: starts a new `group_id` on every sync/keyframe.
pub struct MoqPackager {
  track_alias : UInt64
  publisher_priority : Int32
  mut group_id : UInt64
  mut object_id : UInt64
  mut started : Bool
}

///|
pub fn MoqPackager::new(
  track_alias : UInt64,
  publisher_priority~ : Int32 = 128,
) -> MoqPackager {
  {
    track_alias,
    publisher_priority,
    group_id: 0UL,
    object_id: 0UL,
    started: false,
  }
}

///|
pub fn MoqPackager::push_packet(
  self : MoqPackager,
  pkt : @spec.MediaPacket,
) -> MoqObject {
  if self.started && pkt.sync {
    self.group_id += 1UL
    self.object_id = 0UL
  }
  self.started = true
  let obj : MoqObject = {
    track_alias: self.track_alias,
    group_id: self.group_id,
    subgroup_id: 0UL,
    object_id: self.object_id,
    publisher_priority: self.publisher_priority,
    payload: pkt.data,
  }
  self.object_id += 1UL
  obj
}
