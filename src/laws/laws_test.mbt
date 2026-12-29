///|
test "laws smoke" {
  assert_eq(@laws.clamp_ts_pid(-1), 0)
  assert_eq(@laws.clamp_ts_pid(9000), 8191)
  assert_eq(@laws.clamp_ts_pid(256), 256)
  assert_eq(@laws.remaining_box_bytes(8, 24), 16)
  assert_true(@laws.valid_packet_len(188))
  assert_eq(@laws.pts_wrap_add(8589934590L, 10L), 8L)
  assert_eq(@laws.pts_diff_mod33(8L, 8589934590L), 10L)
  assert_eq(@laws.rescale_q_bound(500L, 100L), 100L)
  assert_true(@laws.nested_box_in_bounds(1000L, 200L, 800L))
  assert_eq(@laws.ebml_vint_width(3), 4)
  assert_eq(@laws.ogg_lacing_len(2, 17), 527)
}
