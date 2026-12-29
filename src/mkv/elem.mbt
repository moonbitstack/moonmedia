///|
/// Matroska / WebM EBML element IDs (RFC 8794 / RFC 9559).
pub let id_ebml : UInt64 = 0x1A45DFA3UL

///|
pub let id_doctype : UInt64 = 0x4282UL

///|
pub let id_segment : UInt64 = 0x18538067UL

///|
pub let id_info : UInt64 = 0x1549A966UL

///|
pub let id_timestamp_scale : UInt64 = 0x2AD7B1UL

///|
pub let id_tracks : UInt64 = 0x1654AE6BUL

///|
pub let id_track_entry : UInt64 = 0xAEUL

///|
pub let id_track_number : UInt64 = 0xD7UL

///|
pub let id_track_type : UInt64 = 0x83UL

///|
pub let id_codec_id : UInt64 = 0x86UL

///|
pub let id_codec_private : UInt64 = 0x63A2UL

///|
pub let id_video : UInt64 = 0xE0UL

///|
pub let id_pixel_width : UInt64 = 0xB0UL

///|
pub let id_pixel_height : UInt64 = 0xBAUL

///|
pub let id_audio : UInt64 = 0xE1UL

///|
pub let id_channels : UInt64 = 0x9FUL

///|
pub let id_cluster : UInt64 = 0x1F43B675UL

///|
pub let id_timestamp : UInt64 = 0xE7UL

///|
pub let id_simple_block : UInt64 = 0xA3UL

///|
pub let id_block_group : UInt64 = 0xA0UL

///|
pub let id_block : UInt64 = 0xA1UL

///|
pub let id_cues : UInt64 = 0x1C53BB6BUL

///|
/// Map a Matroska `CodecID` string to `@spec.CodecId`.
pub fn matroska_codec(name : StringView) -> @spec.CodecId {
  if name == "V_MPEG4/ISO/AVC" {
    @spec.CodecId::H264
  } else if name == "V_MPEGH/ISO/HEVC" {
    @spec.CodecId::H265
  } else if name == "V_AV1" {
    @spec.CodecId::Av1
  } else if name == "V_VP8" {
    @spec.CodecId::Vp8
  } else if name == "V_VP9" {
    @spec.CodecId::Vp9
  } else if name == "A_AAC" {
    @spec.CodecId::Aac
  } else if name == "A_OPUS" {
    @spec.CodecId::Opus
  } else if name == "A_FLAC" {
    @spec.CodecId::Flac
  } else if name == "A_AC3" {
    @spec.CodecId::Ac3
  } else if name == "A_EAC3" {
    @spec.CodecId::Eac3
  } else if name == "A_MPEG/L3" {
    @spec.CodecId::Mp3
  } else if name == "S_TEXT/WEBVTT" {
    @spec.CodecId::WebVtt
  } else {
    @spec.CodecId::Custom(name.to_owned())
  }
}

///|
/// Map a `@spec.CodecId` to a Matroska `CodecID` string.
pub fn codec_to_matroska(codec : @spec.CodecId) -> String {
  match codec {
    @spec.CodecId::H264 => "V_MPEG4/ISO/AVC"
    @spec.CodecId::H265 => "V_MPEGH/ISO/HEVC"
    @spec.CodecId::Av1 => "V_AV1"
    @spec.CodecId::Vp8 => "V_VP8"
    @spec.CodecId::Vp9 => "V_VP9"
    @spec.CodecId::Aac => "A_AAC"
    @spec.CodecId::Opus => "A_OPUS"
    @spec.CodecId::Flac => "A_FLAC"
    @spec.CodecId::Ac3 => "A_AC3"
    @spec.CodecId::Eac3 => "A_EAC3"
    @spec.CodecId::Mp3 => "A_MPEG/L3"
    @spec.CodecId::WebVtt => "S_TEXT/WEBVTT"
    @spec.CodecId::Ttml => "S_TEXT/TTML"
    @spec.CodecId::Scte35 => "D_SCTE35"
    @spec.CodecId::Custom(s) => s
  }
}

///|
/// Split laced Matroska block payloads (none, Xiph, fixed-size, or EBML lacing).
pub fn split_lacing(
  data : BytesView,
  lacing : Int32,
) -> Array[Bytes] raise @spec.MediaError {
  if lacing == 0 {
    return [data.to_owned()]
  }
  if data.length() < 1 {
    raise @spec.MediaError::Truncated(need=1, got=0)
  }
  let count = data[0].to_int() + 1
  let mut pos = 1
  let sizes : Array[Int32] = []
  if lacing == 1 {
    // Xiph lacing
    let mut sum = 0
    for _ in 0..<(count - 1) {
      let mut s = 0
      while true {
        if pos >= data.length() {
          raise @spec.MediaError::Truncated(need=1, got=0)
        }
        let b = data[pos].to_int()
        pos += 1
        s += b
        if b < 255 {
          break
        }
      }
      sizes.push(s)
      sum += s
    }
    sizes.push(data.length() - pos - sum)
  } else if lacing == 2 {
    // Fixed-size lacing
    let rem = data.length() - pos
    let each = rem / count
    for _ in 0..<count {
      sizes.push(each)
    }
  } else {
    // EBML lacing
    let first = read_size(data, pos)
    pos += first.width
    let mut prev = first.value.reinterpret_as_int64()
    sizes.push(prev.to_int())
    let mut sum = prev.to_int()
    for _ in 1..<(count - 1) {
      let d = read_size(data, pos)
      pos += d.width
      let bias = (1L << (d.width * 7 - 1)) - 1L
      let cur = prev + d.value.reinterpret_as_int64() - bias
      sizes.push(cur.to_int())
      sum += cur.to_int()
      prev = cur
    }
    sizes.push(data.length() - pos - sum)
  }
  let out : Array[Bytes] = []
  for sz in sizes {
    if sz < 0 || pos + sz > data.length() {
      raise @spec.MediaError::Truncated(need=sz, got=data.length() - pos)
    }
    out.push(data[pos:pos + sz].to_owned())
    pos += sz
  }
  out
}
