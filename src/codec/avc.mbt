///|
/// Split an Annex-B byte stream (`00 00 01` / `00 00 00 01` start codes) into NAL units.
pub fn annexb_split(data : BytesView) -> Array[Bytes] {
  let nals : Array[Bytes] = []
  let len = data.length()
  let mut i = 0
  let mut nal_start = -1
  while i < len {
    let mut sc_len = 0
    if i + 3 <= len &&
      data[i].to_int() == 0 &&
      data[i + 1].to_int() == 0 &&
      data[i + 2].to_int() == 1 {
      sc_len = 3
    } else if i + 4 <= len &&
      data[i].to_int() == 0 &&
      data[i + 1].to_int() == 0 &&
      data[i + 2].to_int() == 0 &&
      data[i + 3].to_int() == 1 {
      sc_len = 4
    }
    if sc_len > 0 {
      if nal_start >= 0 && i > nal_start {
        nals.push(data[nal_start:i].to_owned())
      }
      i += sc_len
      nal_start = i
    } else {
      i += 1
    }
  }
  if nal_start >= 0 && nal_start < len {
    nals.push(data[nal_start:len].to_owned())
  }
  nals
}

///|
/// Join NAL units into an Annex-B byte stream with 4-byte start codes.
pub fn annexb_join(nals : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  for nal in nals {
    out.push(b'\x00')
    out.push(b'\x00')
    out.push(b'\x00')
    out.push(b'\x01')
    for i in 0..<nal.length() {
      out.push(nal[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// Convert length-prefixed NALUs (AVCC/HVCC) into an array of raw NAL units.
pub fn length_split(
  data : BytesView,
  length_size~ : Int32 = 4,
) -> Array[Bytes] raise @spec.MediaError {
  if length_size != 1 && length_size != 2 && length_size != 4 {
    raise @spec.MediaError::Invalid(why="NAL length_size must be 1, 2, or 4")
  }
  let nals : Array[Bytes] = []
  let mut pos = 0
  let len = data.length()
  while pos < len {
    if pos + length_size > len {
      raise @spec.MediaError::Truncated(need=length_size, got=len - pos)
    }
    let mut n = 0
    for j in 0..<length_size {
      n = (n << 8) | data[pos + j].to_int()
    }
    pos += length_size
    if n < 0 || pos + n > len {
      raise @spec.MediaError::Truncated(need=n, got=len - pos)
    }
    nals.push(data[pos:pos + n].to_owned())
    pos += n
  }
  nals
}

///|
/// Encode raw NAL units into length-prefixed format (AVCC/HVCC).
pub fn length_join(
  nals : Array[Bytes],
  length_size~ : Int32 = 4,
) -> Bytes raise @spec.MediaError {
  if length_size != 1 && length_size != 2 && length_size != 4 {
    raise @spec.MediaError::Invalid(why="NAL length_size must be 1, 2, or 4")
  }
  let out : Array[Byte] = []
  for nal in nals {
    let n = nal.length()
    if length_size == 4 {
      out.push(((n >> 24) & 0xFF).to_byte())
      out.push(((n >> 16) & 0xFF).to_byte())
      out.push(((n >> 8) & 0xFF).to_byte())
      out.push((n & 0xFF).to_byte())
    } else if length_size == 2 {
      if n > 0xFFFF {
        raise @spec.MediaError::Invalid(why="NAL exceeds 16-bit length")
      }
      out.push(((n >> 8) & 0xFF).to_byte())
      out.push((n & 0xFF).to_byte())
    } else {
      if n > 0xFF {
        raise @spec.MediaError::Invalid(why="NAL exceeds 8-bit length")
      }
      out.push((n & 0xFF).to_byte())
    }
    for i in 0..<n {
      out.push(nal[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// Convert Annex-B byte stream directly to length-prefixed format.
pub fn annexb_to_length(
  data : BytesView,
  length_size~ : Int32 = 4,
) -> Bytes raise @spec.MediaError {
  length_join(annexb_split(data), length_size~)
}

///|
/// Convert length-prefixed byte stream directly to Annex-B format.
pub fn length_to_annexb(
  data : BytesView,
  length_size~ : Int32 = 4,
) -> Bytes raise @spec.MediaError {
  annexb_join(length_split(data, length_size~))
}

///|
/// Parsed dimensions from an H.264 SPS NAL unit.
#derive(Eq, @debug.Debug)
pub(all) struct SpsInfo {
  profile_idc : Int32
  compatibility : Int32
  level_idc : Int32
  width : Int32
  height : Int32
}

///|
/// Parse basic H.264 SPS header (profile, compatibility, level, width, height).
pub fn parse_avc_sps(nal : BytesView) -> SpsInfo raise @spec.MediaError {
  if nal.length() < 4 {
    raise @spec.MediaError::Truncated(need=4, got=nal.length())
  }
  let rbsp = strip_epb(nal[1:])
  let br = BitReader::new(rbsp)
  let profile_idc = br.read_bits(8)
  let compatibility = br.read_bits(8)
  let level_idc = br.read_bits(8)
  let _ = br.read_ue() // seq_parameter_set_id
  let mut chroma_format_idc = 1
  if profile_idc == 100 ||
    profile_idc == 110 ||
    profile_idc == 122 ||
    profile_idc == 244 ||
    profile_idc == 44 ||
    profile_idc == 83 ||
    profile_idc == 86 ||
    profile_idc == 118 ||
    profile_idc == 128 ||
    profile_idc == 138 {
    chroma_format_idc = br.read_ue()
    if chroma_format_idc == 3 {
      let _ = br.read_bit() // separate_colour_plane_flag
    }
    let _ = br.read_ue() // bit_depth_luma_minus8
    let _ = br.read_ue() // bit_depth_chroma_minus8
    let _ = br.read_bit() // qpprime_y_zero_transform_bypass_flag
    if br.read_bit() == 1 {
      let count = if chroma_format_idc != 3 { 8 } else { 12 }
      for _ in 0..<count {
        if br.read_bit() == 1 {
          let size = 16
          let mut last = 8
          let mut next = 8
          for _ in 0..<size {
            if next != 0 {
              next = (last + br.read_se() + 256) % 256
            }
            last = if next == 0 { last } else { next }
          }
        }
      }
    }
  }
  let _ = br.read_ue() // log2_max_frame_num_minus4
  let poc_type = br.read_ue()
  if poc_type == 0 {
    let _ = br.read_ue()
  } else if poc_type == 1 {
    let _ = br.read_bit()
    let _ = br.read_se()
    let _ = br.read_se()
    let n = br.read_ue()
    for _ in 0..<n {
      let _ = br.read_se()
    }
  }
  let _ = br.read_ue() // max_num_ref_frames
  let _ = br.read_bit() // gaps_in_frame_num_value_allowed_flag
  let pic_width_in_mbs = br.read_ue() + 1
  let pic_height_in_map_units = br.read_ue() + 1
  let frame_mbs_only = br.read_bit()
  if frame_mbs_only == 0 {
    let _ = br.read_bit()
  }
  let _ = br.read_bit() // direct_8x8_inference_flag
  let mut width = pic_width_in_mbs * 16
  let mut height = (2 - frame_mbs_only) * pic_height_in_map_units * 16
  if br.read_bit() == 1 {
    let crop_l = br.read_ue()
    let crop_r = br.read_ue()
    let crop_t = br.read_ue()
    let crop_b = br.read_ue()
    let sub_w = if chroma_format_idc == 1 || chroma_format_idc == 2 {
      2
    } else {
      1
    }
    let sub_h = if chroma_format_idc == 1 {
      2 * (2 - frame_mbs_only)
    } else {
      2 - frame_mbs_only
    }
    width -= (crop_l + crop_r) * sub_w
    height -= (crop_t + crop_b) * sub_h
  }
  { profile_idc, compatibility, level_idc, width, height, }
}

///|
/// ISO/IEC 14496-15 `AVCDecoderConfigurationRecord` (`avcC`).
#derive(Eq, @debug.Debug)
pub(all) struct AvcDecoderConfig {
  profile_idc : Int32
  compatibility : Int32
  level_idc : Int32
  length_size : Int32
  sps : Array[Bytes]
  pps : Array[Bytes]
}

///|
pub fn AvcDecoderConfig::parse(
  data : BytesView,
) -> AvcDecoderConfig raise @spec.MediaError {
  if data.length() < 7 {
    raise @spec.MediaError::Truncated(need=7, got=data.length())
  }
  if data[0].to_int() != 1 {
    raise @spec.MediaError::Invalid(why="avcC configurationVersion must be 1")
  }
  let profile_idc = data[1].to_int()
  let compatibility = data[2].to_int()
  let level_idc = data[3].to_int()
  let length_size = (data[4].to_int() & 0x03) + 1
  let num_sps = data[5].to_int() & 0x1F
  let mut pos = 6
  let sps : Array[Bytes] = []
  for _ in 0..<num_sps {
    if pos + 2 > data.length() {
      raise @spec.MediaError::Truncated(need=2, got=data.length() - pos)
    }
    let n = (data[pos].to_int() << 8) | data[pos + 1].to_int()
    pos += 2
    if pos + n > data.length() {
      raise @spec.MediaError::Truncated(need=n, got=data.length() - pos)
    }
    sps.push(data[pos:pos + n].to_owned())
    pos += n
  }
  if pos >= data.length() {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let num_pps = data[pos].to_int()
  pos += 1
  let pps : Array[Bytes] = []
  for _ in 0..<num_pps {
    if pos + 2 > data.length() {
      raise @spec.MediaError::Truncated(need=2, got=data.length() - pos)
    }
    let n = (data[pos].to_int() << 8) | data[pos + 1].to_int()
    pos += 2
    if pos + n > data.length() {
      raise @spec.MediaError::Truncated(need=n, got=data.length() - pos)
    }
    pps.push(data[pos:pos + n].to_owned())
    pos += n
  }
  { profile_idc, compatibility, level_idc, length_size, sps, pps, }
}

///|
pub fn AvcDecoderConfig::encode(self : AvcDecoderConfig) -> Bytes {
  let out : Array[Byte] = [
    b'\x01',
    (self.profile_idc & 0xFF).to_byte(),
    (self.compatibility & 0xFF).to_byte(),
    (self.level_idc & 0xFF).to_byte(),
    (0xFC | ((self.length_size - 1) & 0x03)).to_byte(),
    (0xE0 | (self.sps.length() & 0x1F)).to_byte(),
  ]
  for s in self.sps {
    let n = s.length()
    out.push(((n >> 8) & 0xFF).to_byte())
    out.push((n & 0xFF).to_byte())
    for i in 0..<n {
      out.push(s[i])
    }
  }
  out.push((self.pps.length() & 0xFF).to_byte())
  for p in self.pps {
    let n = p.length()
    out.push(((n >> 8) & 0xFF).to_byte())
    out.push((n & 0xFF).to_byte())
    for i in 0..<n {
      out.push(p[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// Generate RFC 6381 `codecs` string (e.g. `avc1.64001f`).
pub fn AvcDecoderConfig::rfc6381(self : AvcDecoderConfig) -> String {
  "avc1." +
  hex2(self.profile_idc) +
  hex2(self.compatibility) +
  hex2(self.level_idc)
}
