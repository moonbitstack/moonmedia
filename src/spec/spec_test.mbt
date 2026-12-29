///|
test "timebase rescale exactness and overflow protection" {
  let r = @spec.tb_90khz.rescale(90000L, @spec.tb_1khz)
  assert_eq(r, 1000L)
  let back = @spec.tb_1khz.rescale(r, @spec.tb_90khz)
  assert_eq(back, 90000L)
  let large = @spec.tb_ns.rescale(1000000000L, @spec.tb_90khz)
  assert_eq(large, 90000L)
  let huge = @spec.tb_90khz.rescale(9223372036854775800L, @spec.tb_ns) catch {
    @spec.MediaError::Invalid(..) => -1L
    _ => -2L
  }
  assert_eq(huge, -1L)
}

///|
test "limits resolve and error classification" {
  let lim = @spec.Limits::resolve(max_samples=100, max_box_depth=8)
  assert_eq(lim.max_samples, 100)
  assert_eq(lim.max_box_depth, 8)
  assert_eq(lim.max_tracks, 256)
  let exceeded_class : @moonward.ErrorClass = try {
    lim.check_samples(101)
    @moonward.ErrorClass::Broken
  } catch {
    e => @moonward.ErrorClassified::error_class(e)
  }
  assert_eq(exceeded_class, @moonward.ErrorClass::Exceeded)
  let refused_class : @moonward.ErrorClass = try {
    let _ = @spec.TimeBase::new(0L, 90000L)
    @moonward.ErrorClass::Broken
  } catch {
    e => @moonward.ErrorClassified::error_class(e)
  }
  assert_eq(refused_class, @moonward.ErrorClass::Refused)
}

///|
test "codec ids" {
  assert_true(@spec.CodecId::H264.is_video())
  assert_true(@spec.CodecId::Opus.is_audio())
  assert_true(@spec.CodecId::WebVtt.is_text())
  assert_eq(@spec.CodecId::Custom("mycc").name(), "mycc")
}
