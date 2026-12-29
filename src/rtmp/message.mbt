// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The message that sets how large a chunk may be.
pub let msg_set_chunk_size : Int32 = 1

///|
/// The message that says a stream was abandoned part way through a message.
pub let msg_abort : Int32 = 2

///|
/// The message that acknowledges how much has been received.
pub let msg_acknowledgement : Int32 = 3

///|
/// The message that carries a user control event, such as a ping.
pub let msg_user_control : Int32 = 4

///|
/// The message that says how large the sender's window is.
pub let msg_window_ack_size : Int32 = 5

///|
/// The message that sets how much bandwidth the peer may use.
pub let msg_set_peer_bandwidth : Int32 = 6

///|
/// An audio message.
pub let msg_audio : Int32 = 8

///|
/// A video message.
pub let msg_video : Int32 = 9

///|
/// A message of data, which is how metadata is sent.
pub let msg_data : Int32 = 18

///|
/// A command, which is how a session is set up.
pub let msg_command : Int32 = 20

///|
/// The default chunk size, before either side says otherwise.
pub let default_chunk_size : Int32 = 128

///|
/// A message: what a chunk stream carries once its chunks are put back together.
#derive(Eq, @debug.Debug)
pub(all) struct Message {
  type_ : Int32
  stream_id : Int32
  /// Milliseconds, and the same for every chunk of the message.
  timestamp : Int32
  payload : Bytes
}

///|
/// A message of `type_` on `stream_id`, carrying `payload`.
pub fn Message::new(
  type_ : Int32,
  stream_id : Int32,
  payload : Bytes,
  timestamp? : Int32,
) -> Message {
  { type_, stream_id, timestamp: timestamp.unwrap_or(0), payload, }
}

///|
/// A protocol control message: a payload of four bytes in most cases, on stream
/// zero, which is where control messages live.
pub fn control(type_ : Int32, payload : Bytes) -> Message {
  Message::new(type_, 0, payload)
}

///|
/// The message that sets the chunk size, which applies to the chunks that follow
/// it and not to itself.
pub fn set_chunk_size(size : Int32) -> Message {
  let buf = @buffer.Buffer()
  write_u32(buf, size)
  control(msg_set_chunk_size, buf.contents())
}

///|
/// The message that says how many bytes may be in flight.
pub fn window_ack_size(size : Int32) -> Message {
  let buf = @buffer.Buffer()
  write_u32(buf, size)
  control(msg_window_ack_size, buf.contents())
}

///|
/// The message that tells the peer how much bandwidth it may use, and how it
/// should react when it goes over.
pub fn set_peer_bandwidth(size : Int32, limit : Int32) -> Message {
  let buf = @buffer.Buffer()
  write_u32(buf, size)
  buf.write_byte(limit.to_byte())
  control(msg_set_peer_bandwidth, buf.contents())
}

///|
/// The message that acknowledges a peer's bytes, which a publisher sends when it
/// has received the window it announced.
pub fn acknowledgement(sequence : Int32) -> Message {
  let buf = @buffer.Buffer()
  write_u32(buf, sequence)
  control(msg_acknowledgement, buf.contents())
}

///|
/// The user control event that answers a ping with a pong.
pub fn pong(timestamp : Int32) -> Message {
  let buf = @buffer.Buffer()
  let event = 0x0007
  buf.write_byte(((event >> 8) & 0xFF).to_byte())
  buf.write_byte((event & 0xFF).to_byte())
  write_u32(buf, timestamp)
  control(msg_user_control, buf.contents())
}
