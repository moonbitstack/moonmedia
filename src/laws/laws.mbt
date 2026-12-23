///|
/// Clamp an MPEG-TS 13-bit packet identifier to `[0, 8191]`.
pub fn clamp_ts_pid(
  pid : Int32,
) -> Int32 where {
  proof_ensure: r => valid_ts_pid(r),
} {
  if pid < 0 {
    0
  } else if pid > 8191 {
    8191
  } else {
    pid
  }
}

///|
/// Compute the remaining ISO BMFF box bytes from `pos` to `size`.
pub fn remaining_box_bytes(
  pos : Int32,
  size : Int32,
) -> Int32 where {
  proof_require: pos >= 0 && size >= 0 && pos <= size,
  proof_ensure: r => r >= 0 && pos + r == size,
} {
  size - pos
}

///|
/// Verify that an MPEG-TS packet length is within `[0, 188]` bytes.
pub fn valid_packet_len(
  len : Int32,
) -> Bool where {
  proof_require: len >= 0 && len <= 188,
  proof_ensure: r => r,
} {
  len >= 0 && len <= 188
}
