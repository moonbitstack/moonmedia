///|
test "moonmedia formal laws" {
  assert_eq(@laws.clamp_ts_pid(-1), 0)
  assert_eq(@laws.clamp_ts_pid(9000), 8191)
  assert_eq(@laws.clamp_ts_pid(256), 256)
  assert_eq(@laws.remaining_box_bytes(8, 128), 120)
  assert_true(@laws.valid_packet_len(188))
}
