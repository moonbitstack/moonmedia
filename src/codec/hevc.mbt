///|
/// NAL unit array entry inside an ISO/IEC 14496-15 `hvcC` box.
#derive(Eq, @debug.Debug)
pub(all) struct HevcNalArray {
  array_completeness : Bool
  nal_type : Int32
  nals : Array[Bytes]
}

///|
/// ISO/IEC 14496-15 `HEVCDecoderConfigurationRecord` (`hvcC`).
#derive(Eq, @debug.Debug)
pub(all) struct HevcDecoderConfig {
  general_profile_space : Int32
  general_tier_flag : Bool
  general_profile_idc : Int32
  general_profile_compat : UInt32
  general_constraint_flags : UInt64
  general_level_idc : Int32
  chroma_format : Int32
  bit_depth_luma : Int32
  bit_depth_chroma : Int32
  length_size : Int32
  arrays : Array[HevcNalArray]
}

///|
pub fn HevcDecoderConfig::parse(
  data : BytesView,
) -> HevcDecoderConfig raise @spec.MediaError {
  if data.length() < 23 {
    raise @spec.MediaError::Truncated(need=23, got=data.length())
  }
  if data[0].to_int() != 1 {
    raise @spec.MediaError::Invalid(why="hvcC configurationVersion must be 1")
  }
  let b1 = data[1].to_int()
  let general_profile_space = (b1 >> 6) & 0x03
  let general_tier_flag = ((b1 >> 5) & 0x01) != 0
  let general_profile_idc = b1 & 0x1F
  let general_profile_compat = (data[2].to_int().reinterpret_as_uint() << 24) |
    (data[3].to_int().reinterpret_as_uint() << 16) |
    (data[4].to_int().reinterpret_as_uint() << 8) |
    data[5].to_int().reinterpret_as_uint()
  let mut general_constraint_flags = 0UL
  for i in 6..<12 {
    general_constraint_flags = (general_constraint_flags << 8) |
      data[i].to_int().to_uint64()
  }
  let general_level_idc = data[12].to_int()
  let chroma_format = data[16].to_int() & 0x03
  let bit_depth_luma = (data[17].to_int() & 0x07) + 8
  let bit_depth_chroma = (data[18].to_int() & 0x07) + 8
  let length_size = (data[21].to_int() & 0x03) + 1
  let num_arrays = data[22].to_int()
  let mut pos = 23
  let arrays : Array[HevcNalArray] = []
  for _ in 0..<num_arrays {
    if pos + 3 > data.length() {
      raise @spec.MediaError::Truncated(need=3, got=data.length() - pos)
    }
    let hdr = data[pos].to_int()
    let array_completeness = ((hdr >> 7) & 1) != 0
    let nal_type = hdr & 0x3F
    let count = (data[pos + 1].to_int() << 8) | data[pos + 2].to_int()
    pos += 3
    let nals : Array[Bytes] = []
    for _ in 0..<count {
      if pos + 2 > data.length() {
        raise @spec.MediaError::Truncated(need=2, got=data.length() - pos)
      }
      let n = (data[pos].to_int() << 8) | data[pos + 1].to_int()
      pos += 2
      if pos + n > data.length() {
        raise @spec.MediaError::Truncated(need=n, got=data.length() - pos)
      }
      nals.push(data[pos:pos + n].to_owned())
      pos += n
    }
    arrays.push({ array_completeness, nal_type, nals, })
  }
  {
    general_profile_space,
    general_tier_flag,
    general_profile_idc,
    general_profile_compat,
    general_constraint_flags,
    general_level_idc,
    chroma_format,
    bit_depth_luma,
    bit_depth_chroma,
    length_size,
    arrays,
  }
}

///|
pub fn HevcDecoderConfig::encode(self : HevcDecoderConfig) -> Bytes {
  let out : Array[Byte] = [
    b'\x01',
    (((self.general_profile_space & 0x03) << 6) |
    (if self.general_tier_flag { 0x20 } else { 0 }) |
    (self.general_profile_idc & 0x1F)).to_byte(),
    ((self.general_profile_compat >> 24) & 0xFFU).to_byte(),
    ((self.general_profile_compat >> 16) & 0xFFU).to_byte(),
    ((self.general_profile_compat >> 8) & 0xFFU).to_byte(),
    (self.general_profile_compat & 0xFFU).to_byte(),
  ]
  for shift in [40, 32, 24, 16, 8, 0] {
    out.push(((self.general_constraint_flags >> shift) & 0xFFUL).to_byte())
  }
  out.push((self.general_level_idc & 0xFF).to_byte())
  out.push(b'\xF0')
  out.push(b'\x00')
  out.push(b'\xFC')
  out.push((0xFC | (self.chroma_format & 0x03)).to_byte())
  out.push((0xF8 | ((self.bit_depth_luma - 8) & 0x07)).to_byte())
  out.push((0xF8 | ((self.bit_depth_chroma - 8) & 0x07)).to_byte())
  out.push(b'\x00')
  out.push(b'\x00')
  out.push((0x0C | ((self.length_size - 1) & 0x03)).to_byte())
  out.push((self.arrays.length() & 0xFF).to_byte())
  for a in self.arrays {
    let hdr = (if a.array_completeness { 0x80 } else { 0 }) |
      (a.nal_type & 0x3F)
    out.push(hdr.to_byte())
    let count = a.nals.length()
    out.push(((count >> 8) & 0xFF).to_byte())
    out.push((count & 0xFF).to_byte())
    for nal in a.nals {
      let n = nal.length()
      out.push(((n >> 8) & 0xFF).to_byte())
      out.push((n & 0xFF).to_byte())
      for i in 0..<n {
        out.push(nal[i])
      }
    }
  }
  Bytes::from_array(out)
}

///|
/// Generate RFC 6381 `codecs` string (e.g. `hvc1.1.6.L93.B0`).
pub fn HevcDecoderConfig::rfc6381(self : HevcDecoderConfig) -> String {
  let space = match self.general_profile_space {
    1 => "A"
    2 => "B"
    3 => "C"
    _ => ""
  }
  let tier = if self.general_tier_flag { "H" } else { "L" }
  // Reverse bit order of compat flags per ISO/IEC 14496-15 E.3
  let mut rev = 0U
  for i in 0..<32 {
    if ((self.general_profile_compat >> i) & 1U) != 0U {
      rev = rev | (1U << (31 - i))
    }
  }
  let compat = rev.to_string(radix=16)
  let base = "hvc1.\{space}\{self.general_profile_idc}.\{compat}.\{tier}\{self.general_level_idc}"
  let b0 = ((self.general_constraint_flags >> 40) & 0xFFUL).to_int()
  if b0 != 0 {
    base + "." + hex2(b0).to_upper()
  } else {
    base
  }
}

///|
/// Convert a byte to lowercase two-digit hex.
fn hex2(b : Int32) -> String {
  let digits = "0123456789abcdef"
  let hi = (b >> 4) & 0xF
  let lo = b & 0xF
  let out = StringBuilder()
  out.write_char(digits[hi].to_int().unsafe_to_char())
  out.write_char(digits[lo].to_int().unsafe_to_char())
  out.to_string()
}

///|
/// Remove H.264/HEVC emulation prevention bytes (`00 00 03` -> `00 00`).
pub fn strip_epb(src : BytesView) -> Bytes {
  let out : Array[Byte] = []
  let len = src.length()
  let mut i = 0
  let mut zeros = 0
  while i < len {
    let b = src[i].to_int()
    if zeros >= 2 && b == 3 {
      zeros = 0
      i += 1
      continue
    }
    out.push(src[i])
    if b == 0 {
      zeros += 1
    } else {
      zeros = 0
    }
    i += 1
  }
  Bytes::from_array(out)
}

///|
/// Minimal MSB-first bitstream reader for SPS / OBU header parsing.
priv struct BitReader {
  data : Bytes
  mut bit_pos : Int32
}

///|
fn BitReader::new(data : Bytes) -> BitReader {
  { data, bit_pos: 0, }
}

///|
fn BitReader::bits_left(self : BitReader) -> Int32 {
  self.data.length() * 8 - self.bit_pos
}

///|
fn BitReader::read_bit(self : BitReader) -> Int32 raise @spec.MediaError {
  if self.bits_left() < 1 {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let byte_idx = self.bit_pos / 8
  let bit_idx = 7 - self.bit_pos % 8
  self.bit_pos += 1
  (self.data[byte_idx].to_int() >> bit_idx) & 1
}

///|
fn BitReader::read_bits(
  self : BitReader,
  n : Int32,
) -> Int32 raise @spec.MediaError {
  if n == 0 {
    return 0
  }
  if self.bits_left() < n {
    raise @spec.MediaError::Truncated(need=n, got=self.bits_left())
  }
  let mut v = 0
  for _ in 0..<n {
    v = (v << 1) | self.read_bit()
  }
  v
}

///|
fn BitReader::read_ue(self : BitReader) -> Int32 raise @spec.MediaError {
  let mut zeros = 0
  while self.read_bit() == 0 {
    zeros += 1
    if zeros > 31 {
      raise @spec.MediaError::Invalid(why="Exp-Golomb overflow")
    }
  }
  if zeros == 0 {
    return 0
  }
  let rest = self.read_bits(zeros)
  (1 << zeros) - 1 + rest
}

///|
fn BitReader::read_se(self : BitReader) -> Int32 raise @spec.MediaError {
  let code = self.read_ue()
  if (code & 1) == 1 {
    (code + 1) / 2
  } else {
    -(code / 2)
  }
}
