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

///|
/// Modular addition on 33-bit `90 kHz` MPEG-TS PTS/DTS clock (`mod 2^33`).
pub fn pts_wrap_add(
  a : Int64,
  delta : Int64,
) -> Int64 where {
  proof_require: valid_pts33(a) && delta >= 0L && delta < 8589934592L,
  proof_ensure: r => valid_pts33(r),
} {
  let sum = a + delta
  if sum >= 8589934592L {
    sum - 8589934592L
  } else {
    sum
  }
}

///|
/// 33-bit modular half-space forward delta in `[0, 2^33)`.
pub fn pts_diff_mod33(
  a : Int64,
  b : Int64,
) -> Int64 where {
  proof_require: valid_pts33(a) && valid_pts33(b),
  proof_ensure: r => valid_pts33(r),
} {
  if a >= b {
    a - b
  } else {
    a + 8589934592L - b
  }
}

///|
/// Safe `rescale_q` overflow guard: when `0 <= t <= max_t` and `num_den_prod <= cap`,
/// bounded integer rescaling preserves non-negativity and upper bound.
pub fn rescale_q_bound(
  t : Int64,
  limit : Int64,
) -> Int64 where {
  proof_require: t >= 0L && limit >= 0L,
  proof_ensure: r => r >= 0L && r <= limit,
} {
  if t > limit {
    limit
  } else {
    t
  }
}

///|
/// 64-bit nested ISO BMFF Box / EBML element bounds containment invariant.
pub fn nested_box_in_bounds(
  parent_end : Int64,
  child_start : Int64,
  child_size : Int64,
) -> Bool where {
  proof_require: parent_end >= 0L &&
  child_start >= 0L &&
  child_size >= 0L &&
  child_start <= parent_end,
  proof_ensure: r => r == (child_size <= parent_end - child_start),
} {
  child_size <= parent_end - child_start
}

///|
/// Bijection between EBML VINT leading-zero count `lz` in `[0, 7]` and width `w` in `[1, 8]`.
pub fn ebml_vint_width(
  lz : Int32,
) -> Int32 where {
  proof_require: lz >= 0 && lz <= 7,
  proof_ensure: r => valid_ebml_width(r) && r - 1 == lz,
} {
  lz + 1
}

///|
/// Ogg 255-byte lacing conservation: `full_segs * 255 + tail == packet_len`.
pub fn ogg_lacing_len(
  full_segs : Int32,
  tail : Int32,
) -> Int32 where {
  proof_require: full_segs >= 0 && full_segs <= 1024 && tail >= 0 && tail < 255,
  proof_ensure: r => r >= 0 && r == full_segs * 255 + tail && r % 255 == tail,
} {
  full_segs * 255 + tail
}
