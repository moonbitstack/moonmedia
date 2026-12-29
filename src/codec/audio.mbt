///|
let aac_sample_rates : Array[Int32] = [
  96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000,
  7350,
]

///|
/// ISO/IEC 14496-3 AAC `AudioSpecificConfig` (from `esds` or ADTS).
#derive(Eq, @debug.Debug)
pub(all) struct AudioSpecificConfig {
  object_type : Int32
  freq_index : Int32
  sample_rate : Int32
  channel_config : Int32
}

///|
pub fn AudioSpecificConfig::parse(
  data : BytesView,
) -> AudioSpecificConfig raise @spec.MediaError {
  if data.length() < 2 {
    raise @spec.MediaError::Truncated(need=2, got=data.length())
  }
  let br = BitReader::new(data.to_owned())
  let mut object_type = br.read_bits(5)
  if object_type == 31 {
    object_type = 32 + br.read_bits(6)
  }
  let freq_index = br.read_bits(4)
  let sample_rate = if freq_index == 15 {
    br.read_bits(24)
  } else if freq_index < aac_sample_rates.length() {
    aac_sample_rates[freq_index]
  } else {
    raise @spec.MediaError::Invalid(why="invalid AAC frequency index")
  }
  let channel_config = br.read_bits(4)
  { object_type, freq_index, sample_rate, channel_config, }
}

///|
pub fn AudioSpecificConfig::encode(self : AudioSpecificConfig) -> Bytes {
  let b0 = ((self.object_type & 0x1F) << 3) | ((self.freq_index >> 1) & 0x07)
  let b1 = ((self.freq_index & 0x01) << 7) | ((self.channel_config & 0x0F) << 3)
  Bytes::from_array([b0.to_byte(), b1.to_byte()])
}

///|
/// Encode a 7-byte ADTS header for a raw AAC frame payload of length `frame_len`.
pub fn AudioSpecificConfig::adts_header(
  self : AudioSpecificConfig,
  frame_len : Int32,
) -> Bytes {
  let full_len = frame_len + 7
  let profile = (self.object_type - 1) & 0x03
  let ch = self.channel_config & 0x07
  let freq = self.freq_index & 0x0F
  Bytes::from_array([
    b'\xFF',
    b'\xF1',
    ((profile << 6) | (freq << 2) | (ch >> 2)).to_byte(),
    (((ch & 0x03) << 6) | ((full_len >> 11) & 0x03)).to_byte(),
    ((full_len >> 3) & 0xFF).to_byte(),
    (((full_len & 0x07) << 5) | 0x1F).to_byte(),
    b'\xFC',
  ])
}

///|
/// Parse a 7-byte ADTS header into `AudioSpecificConfig` and full frame length.
pub fn parse_adts_header(
  data : BytesView,
) -> (AudioSpecificConfig, Int32) raise @spec.MediaError {
  if data.length() < 7 {
    raise @spec.MediaError::Truncated(need=7, got=data.length())
  }
  if data[0].to_int() != 0xFF || (data[1].to_int() & 0xF6) != 0xF0 {
    raise @spec.MediaError::Invalid(why="bad ADTS syncword")
  }
  let object_type = ((data[2].to_int() >> 6) & 0x03) + 1
  let freq_index = (data[2].to_int() >> 2) & 0x0F
  let channel_config = ((data[2].to_int() & 0x01) << 2) |
    ((data[3].to_int() >> 6) & 0x03)
  let frame_len = ((data[3].to_int() & 0x03) << 11) |
    (data[4].to_int() << 3) |
    ((data[5].to_int() >> 5) & 0x07)
  let sample_rate = if freq_index < aac_sample_rates.length() {
    aac_sample_rates[freq_index]
  } else {
    raise @spec.MediaError::Invalid(why="invalid ADTS freq_index")
  }
  ({ object_type, freq_index, sample_rate, channel_config, }, frame_len)
}

///|
/// Generate RFC 6381 `codecs` string (e.g. `mp4a.40.2`).
pub fn AudioSpecificConfig::rfc6381(self : AudioSpecificConfig) -> String {
  "mp4a.40.\{self.object_type}"
}

///|
/// RFC 7845 Opus identification header (`OpusHead`) / ISOBMFF `dOps`.
#derive(Eq, @debug.Debug)
pub(all) struct OpusHead {
  version : Int32
  channels : Int32
  pre_skip : Int32
  input_sample_rate : UInt32
  output_gain : Int32
  mapping_family : Int32
}

///|
pub fn OpusHead::parse(data : BytesView) -> OpusHead raise @spec.MediaError {
  if data.length() < 19 {
    raise @spec.MediaError::Truncated(need=19, got=data.length())
  }
  let magic = data[0:8].to_owned()
  if magic != b"OpusHead" {
    raise @spec.MediaError::Invalid(why="expected OpusHead magic")
  }
  let version = data[8].to_int()
  let channels = data[9].to_int()
  let pre_skip = data[10].to_int() | (data[11].to_int() << 8)
  let input_sample_rate = data[12].to_int().reinterpret_as_uint() |
    (data[13].to_int().reinterpret_as_uint() << 8) |
    (data[14].to_int().reinterpret_as_uint() << 16) |
    (data[15].to_int().reinterpret_as_uint() << 24)
  let raw_gain = data[16].to_int() | (data[17].to_int() << 8)
  let output_gain = if raw_gain >= 0x8000 {
    raw_gain - 0x10000
  } else {
    raw_gain
  }
  let mapping_family = data[18].to_int()
  {
    version,
    channels,
    pre_skip,
    input_sample_rate,
    output_gain,
    mapping_family,
  }
}

///|
pub fn OpusHead::encode(self : OpusHead) -> Bytes {
  let out : Array[Byte] = [
    b'O',
    b'p',
    b'u',
    b's',
    b'H',
    b'e',
    b'a',
    b'd',
    (self.version & 0xFF).to_byte(),
    (self.channels & 0xFF).to_byte(),
    (self.pre_skip & 0xFF).to_byte(),
    ((self.pre_skip >> 8) & 0xFF).to_byte(),
    (self.input_sample_rate & 0xFFU).to_byte(),
    ((self.input_sample_rate >> 8) & 0xFFU).to_byte(),
    ((self.input_sample_rate >> 16) & 0xFFU).to_byte(),
    ((self.input_sample_rate >> 24) & 0xFFU).to_byte(),
    (self.output_gain & 0xFF).to_byte(),
    ((self.output_gain >> 8) & 0xFF).to_byte(),
    (self.mapping_family & 0xFF).to_byte(),
  ]
  Bytes::from_array(out)
}

///|
/// RFC 6381 `codecs` string for Opus.
pub fn OpusHead::rfc6381(_self : OpusHead) -> String {
  "opus"
}

///|
/// FLAC `STREAMINFO` metadata block (`dfLa`).
#derive(Eq, @debug.Debug)
pub(all) struct FlacStreamInfo {
  min_block_size : Int32
  max_block_size : Int32
  sample_rate : Int32
  channels : Int32
  bits_per_sample : Int32
  total_samples : Int64
}

///|
pub fn FlacStreamInfo::parse(
  data : BytesView,
) -> FlacStreamInfo raise @spec.MediaError {
  if data.length() < 18 {
    raise @spec.MediaError::Truncated(need=18, got=data.length())
  }
  let min_block_size = (data[0].to_int() << 8) | data[1].to_int()
  let max_block_size = (data[2].to_int() << 8) | data[3].to_int()
  let sample_rate = (data[10].to_int() << 12) |
    (data[11].to_int() << 4) |
    ((data[12].to_int() >> 4) & 0x0F)
  let channels = ((data[12].to_int() >> 1) & 0x07) + 1
  let bits_per_sample = (
      ((data[12].to_int() & 0x01) << 4) | ((data[13].to_int() >> 4) & 0x0F)
    ) +
    1
  let total_samples = ((data[13].to_int() & 0x0F).to_int64() << 32) |
    (data[14].to_int().to_int64() << 24) |
    (data[15].to_int().to_int64() << 16) |
    (data[16].to_int().to_int64() << 8) |
    data[17].to_int().to_int64()
  {
    min_block_size,
    max_block_size,
    sample_rate,
    channels,
    bits_per_sample,
    total_samples,
  }
}

///|
pub fn FlacStreamInfo::rfc6381(_self : FlacStreamInfo) -> String {
  "fLaC"
}

///|
/// Synthesize a default RFC 6381 `codecs` string for a `CodecId`.
pub fn rfc6381_of(codec : @spec.CodecId) -> String {
  match codec {
    @spec.CodecId::H264 => "avc1.64001f"
    @spec.CodecId::H265 => "hvc1.1.6.L93.B0"
    @spec.CodecId::Av1 => "av01.0.04M.08"
    @spec.CodecId::Vp8 => "vp8"
    @spec.CodecId::Vp9 => "vp09.00.10.08"
    @spec.CodecId::Aac => "mp4a.40.2"
    @spec.CodecId::Opus => "opus"
    @spec.CodecId::Flac => "fLaC"
    @spec.CodecId::Ac3 => "ac-3"
    @spec.CodecId::Eac3 => "ec-3"
    @spec.CodecId::Mp3 => "mp4a.40.34"
    @spec.CodecId::WebVtt => "wvtt"
    @spec.CodecId::Ttml => "stpp"
    @spec.CodecId::Scte35 => "scte35"
    @spec.CodecId::Custom(s) => s
  }
}
