///|
/// AV1-ISOBMFF `AV1CodecConfigurationRecord` (`av1C`).
#derive(Eq, @debug.Debug)
pub(all) struct Av1CodecConfig {
  seq_profile : Int32
  seq_level_idx_0 : Int32
  seq_tier_0 : Bool
  high_bitdepth : Bool
  twelve_bit : Bool
  monochrome : Bool
  chroma_subsampling_x : Bool
  chroma_subsampling_y : Bool
  chroma_sample_position : Int32
  config_obus : Bytes
}

///|
pub fn Av1CodecConfig::parse(
  data : BytesView,
) -> Av1CodecConfig raise @spec.MediaError {
  if data.length() < 4 {
    raise @spec.MediaError::Truncated(need=4, got=data.length())
  }
  let b0 = data[0].to_int()
  if (b0 & 0x80) == 0 || (b0 & 0x7F) != 1 {
    raise @spec.MediaError::Invalid(why="av1C marker/version must be 1/1")
  }
  let b1 = data[1].to_int()
  let seq_profile = (b1 >> 5) & 0x07
  let seq_level_idx_0 = b1 & 0x1F
  let b2 = data[2].to_int()
  let seq_tier_0 = ((b2 >> 7) & 1) != 0
  let high_bitdepth = ((b2 >> 6) & 1) != 0
  let twelve_bit = ((b2 >> 5) & 1) != 0
  let monochrome = ((b2 >> 4) & 1) != 0
  let chroma_subsampling_x = ((b2 >> 3) & 1) != 0
  let chroma_subsampling_y = ((b2 >> 2) & 1) != 0
  let chroma_sample_position = b2 & 0x03
  let config_obus = data[4:].to_owned()
  {
    seq_profile,
    seq_level_idx_0,
    seq_tier_0,
    high_bitdepth,
    twelve_bit,
    monochrome,
    chroma_subsampling_x,
    chroma_subsampling_y,
    chroma_sample_position,
    config_obus,
  }
}

///|
pub fn Av1CodecConfig::encode(self : Av1CodecConfig) -> Bytes {
  let b1 = ((self.seq_profile & 0x07) << 5) | (self.seq_level_idx_0 & 0x1F)
  let b2 = (if self.seq_tier_0 { 0x80 } else { 0 }) |
    (if self.high_bitdepth { 0x40 } else { 0 }) |
    (if self.twelve_bit { 0x20 } else { 0 }) |
    (if self.monochrome { 0x10 } else { 0 }) |
    (if self.chroma_subsampling_x { 0x08 } else { 0 }) |
    (if self.chroma_subsampling_y { 0x04 } else { 0 }) |
    (self.chroma_sample_position & 0x03)
  let out : Array[Byte] = [b'\x81', b1.to_byte(), b2.to_byte(), b'\x00']
  for i in 0..<self.config_obus.length() {
    out.push(self.config_obus[i])
  }
  Bytes::from_array(out)
}

///|
pub fn Av1CodecConfig::bit_depth(self : Av1CodecConfig) -> Int32 {
  if self.high_bitdepth {
    if self.twelve_bit {
      12
    } else {
      10
    }
  } else {
    8
  }
}

///|
/// Generate RFC 6381 `codecs` string (e.g. `av01.0.04M.08`).
pub fn Av1CodecConfig::rfc6381(self : Av1CodecConfig) -> String {
  let lvl = if self.seq_level_idx_0 < 10 {
    "0\{self.seq_level_idx_0}"
  } else {
    "\{self.seq_level_idx_0}"
  }
  let tier = if self.seq_tier_0 { "H" } else { "M" }
  let bd = self.bit_depth()
  let bds = if bd < 10 { "0\{bd}" } else { "\{bd}" }
  "av01.\{self.seq_profile}.\{lvl}\{tier}.\{bds}"
}

///|
/// VP9 `VPCodecConfigurationRecord` (`vpcC` payload after FullBox header).
#derive(Eq, @debug.Debug)
pub(all) struct Vp9CodecConfig {
  profile : Int32
  level : Int32
  bit_depth : Int32
  chroma_subsampling : Int32
  video_full_range : Bool
  colour_primaries : Int32
  transfer_characteristics : Int32
  matrix_coefficients : Int32
}

///|
pub fn Vp9CodecConfig::parse(
  data : BytesView,
) -> Vp9CodecConfig raise @spec.MediaError {
  if data.length() < 8 {
    raise @spec.MediaError::Truncated(need=8, got=data.length())
  }
  let profile = data[0].to_int()
  let level = data[1].to_int()
  let b2 = data[2].to_int()
  let bit_depth = (b2 >> 4) & 0x0F
  let chroma_subsampling = (b2 >> 1) & 0x07
  let video_full_range = (b2 & 1) != 0
  let colour_primaries = data[3].to_int()
  let transfer_characteristics = data[4].to_int()
  let matrix_coefficients = data[5].to_int()
  {
    profile,
    level,
    bit_depth,
    chroma_subsampling,
    video_full_range,
    colour_primaries,
    transfer_characteristics,
    matrix_coefficients,
  }
}

///|
pub fn Vp9CodecConfig::encode(self : Vp9CodecConfig) -> Bytes {
  let b2 = ((self.bit_depth & 0x0F) << 4) |
    ((self.chroma_subsampling & 0x07) << 1) |
    (if self.video_full_range { 1 } else { 0 })
  Bytes::from_array([
    (self.profile & 0xFF).to_byte(),
    (self.level & 0xFF).to_byte(),
    b2.to_byte(),
    (self.colour_primaries & 0xFF).to_byte(),
    (self.transfer_characteristics & 0xFF).to_byte(),
    (self.matrix_coefficients & 0xFF).to_byte(),
    b'\x00',
    b'\x00',
  ])
}

///|
/// Generate RFC 6381 `codecs` string (e.g. `vp09.00.10.08`).
pub fn Vp9CodecConfig::rfc6381(self : Vp9CodecConfig) -> String {
  let p = if self.profile < 10 { "0\{self.profile}" } else { "\{self.profile}" }
  let l = if self.level < 10 { "0\{self.level}" } else { "\{self.level}" }
  let b = if self.bit_depth < 10 {
    "0\{self.bit_depth}"
  } else {
    "\{self.bit_depth}"
  }
  "vp09.\{p}.\{l}.\{b}"
}
