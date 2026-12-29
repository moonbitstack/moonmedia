///|
test "annex-b and length-prefixed roundtrip" {
  let nals = [b"\x67\x64\x00\x1f", b"\x68\xeb\xe3\xcb", b"\x65\x88\x84\x00"]
  let ab = @codec.annexb_join(nals)
  assert_eq(@codec.annexb_split(ab), nals)
  let lp = @codec.annexb_to_length(ab)
  assert_eq(@codec.length_to_annexb(lp), ab)
  assert_eq(@codec.length_split(lp), nals)
}

///|
test "avcC and rfc6381" {
  let cfg : @codec.AvcDecoderConfig = {
    profile_idc: 0x64,
    compatibility: 0x00,
    level_idc: 0x1F,
    length_size: 4,
    sps: [b"\x67\x64\x00\x1f\xac"],
    pps: [b"\x68\xeb\xe3\xcb"],
  }
  let enc = cfg.encode()
  let dec = @codec.AvcDecoderConfig::parse(enc)
  assert_eq(dec, cfg)
  assert_eq(dec.rfc6381(), "avc1.64001f")
}

///|
test "hvcC av1C vpcC roundtrip and rfc6381" {
  let hevc : @codec.HevcDecoderConfig = {
    general_profile_space: 0,
    general_tier_flag: false,
    general_profile_idc: 1,
    general_profile_compat: 0x60000000U,
    general_constraint_flags: 0xB00000000000UL,
    general_level_idc: 93,
    chroma_format: 1,
    bit_depth_luma: 8,
    bit_depth_chroma: 8,
    length_size: 4,
    arrays: [],
  }
  assert_eq(@codec.HevcDecoderConfig::parse(hevc.encode()), hevc)
  assert_eq(hevc.rfc6381(), "hvc1.1.6.L93.B0")
  let av1 : @codec.Av1CodecConfig = {
    seq_profile: 0,
    seq_level_idx_0: 4,
    seq_tier_0: false,
    high_bitdepth: false,
    twelve_bit: false,
    monochrome: false,
    chroma_subsampling_x: true,
    chroma_subsampling_y: true,
    chroma_sample_position: 0,
    config_obus: Bytes::make(0, 0),
  }
  assert_eq(@codec.Av1CodecConfig::parse(av1.encode()), av1)
  assert_eq(av1.rfc6381(), "av01.0.04M.08")
  let vp9 : @codec.Vp9CodecConfig = {
    profile: 0,
    level: 10,
    bit_depth: 8,
    chroma_subsampling: 1,
    video_full_range: false,
    colour_primaries: 1,
    transfer_characteristics: 1,
    matrix_coefficients: 1,
  }
  assert_eq(@codec.Vp9CodecConfig::parse(vp9.encode()), vp9)
  assert_eq(vp9.rfc6381(), "vp09.00.10.08")
}

///|
test "aac adts and opus head roundtrip" {
  let asc : @codec.AudioSpecificConfig = {
    object_type: 2,
    freq_index: 3,
    sample_rate: 48000,
    channel_config: 2,
  }
  assert_eq(@codec.AudioSpecificConfig::parse(asc.encode()), asc)
  assert_eq(asc.rfc6381(), "mp4a.40.2")
  let adts = asc.adts_header(128)
  let (parsed_asc, full_len) = @codec.parse_adts_header(adts)
  assert_eq(parsed_asc, asc)
  assert_eq(full_len, 135)
  let opus : @codec.OpusHead = {
    version: 1,
    channels: 2,
    pre_skip: 312,
    input_sample_rate: 48000U,
    output_gain: 0,
    mapping_family: 0,
  }
  assert_eq(@codec.OpusHead::parse(opus.encode()), opus)
  assert_eq(opus.rfc6381(), "opus")
}
