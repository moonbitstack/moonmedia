///|
fn be_u32(data : BytesView, at : Int32) -> UInt32 {
  (data[at].to_int().reinterpret_as_uint() << 24) |
  (data[at + 1].to_int().reinterpret_as_uint() << 16) |
  (data[at + 2].to_int().reinterpret_as_uint() << 8) |
  data[at + 3].to_int().reinterpret_as_uint()
}

///|
fn be_u64(data : BytesView, at : Int32) -> UInt64 {
  (be_u32(data, at).to_uint64() << 32) | be_u32(data, at + 4).to_uint64()
}

///|
fn put_be32(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte((v & 0xFFU).to_byte())
}

///|
fn put_be64(buf : @buffer.Buffer, v : UInt64) -> Unit {
  put_be32(buf, (v >> 32).to_uint())
  put_be32(buf, (v & 0xFFFFFFFFUL).to_uint())
}

///|
/// ISO/IEC 23001-7 `pssh` (Protection System Specific Header Box).
#derive(Eq, @debug.Debug)
pub(all) struct Pssh {
  version : Int32
  system_id : Bytes
  key_ids : Array[Bytes]
  data : Bytes
}

///|
pub fn Pssh::parse(b : Box) -> Pssh raise Mp4Error {
  let p = b.raw()[:]
  if p.length() < 24 {
    raise Malformed(
      at=0,
      want="24-byte pssh header",
      got=p.length().to_string(),
    )
  }
  let version = p[0].to_int()
  let system_id = p[4:20].to_owned()
  let mut pos = 20
  let key_ids : Array[Bytes] = []
  if version > 0 {
    let count = be_u32(p, pos).reinterpret_as_int()
    pos += 4
    for _ in 0..<count {
      if pos + 16 > p.length() {
        raise Malformed(
          at=pos,
          want="16-byte key id",
          got=(p.length() - pos).to_string(),
        )
      }
      key_ids.push(p[pos:pos + 16].to_owned())
      pos += 16
    }
  }
  if pos + 4 > p.length() {
    raise Malformed(
      at=pos,
      want="4-byte pssh data length",
      got=(p.length() - pos).to_string(),
    )
  }
  let data_len = be_u32(p, pos).reinterpret_as_int()
  pos += 4
  if pos + data_len > p.length() {
    raise Malformed(
      at=pos,
      want="pssh data bytes",
      got=(p.length() - pos).to_string(),
    )
  }
  let data = p[pos:pos + data_len].to_owned()
  { version, system_id, key_ids, data, }
}

///|
pub fn Pssh::encode(self : Pssh) -> Bytes {
  let body = @buffer.Buffer()
  body.write_byte((self.version & 0xFF).to_byte())
  body.write_bytesview(b"\x00\x00\x00")
  body.write_bytesview(self.system_id)
  if self.version > 0 {
    put_be32(body, self.key_ids.length().reinterpret_as_uint())
    for kid in self.key_ids {
      body.write_bytesview(kid)
    }
  }
  put_be32(body, self.data.length().reinterpret_as_uint())
  body.write_bytesview(self.data)
  Box::bytes("pssh", body.contents()).encode()
}

///|
/// ISO/IEC 14496-12 `schm` (Scheme Type Box, e.g. `cenc` or `cbcs`).
#derive(Eq, @debug.Debug)
pub(all) struct Schm {
  scheme_type : String
  scheme_version : UInt32
}

///|
pub fn Schm::parse(b : Box) -> Schm raise Mp4Error {
  let p = b.raw()[:]
  if p.length() < 12 {
    raise Malformed(
      at=0,
      want="12-byte schm header",
      got=p.length().to_string(),
    )
  }
  { scheme_type: @utf8.decode_lossy(p[4:8]), scheme_version: be_u32(p, 8), }
}

///|
pub fn Schm::encode(self : Schm) -> Bytes {
  let body = @buffer.Buffer()
  body.write_bytesview(b"\x00\x00\x00\x00")
  body.write_string_utf8(self.scheme_type)
  put_be32(body, self.scheme_version)
  Box::bytes("schm", body.contents()).encode()
}

///|
/// ISO/IEC 23001-7 `tenc` (Track Encryption Box).
#derive(Eq, @debug.Debug)
pub(all) struct Tenc {
  default_crypt_byte_block : Int32
  default_skip_byte_block : Int32
  default_is_protected : Int32
  default_per_sample_iv_size : Int32
  default_kid : Bytes
  default_constant_iv : Bytes
}

///|
pub fn Tenc::parse(b : Box) -> Tenc raise Mp4Error {
  let p = b.raw()[:]
  if p.length() < 24 {
    raise Malformed(
      at=0,
      want="24-byte tenc header",
      got=p.length().to_string(),
    )
  }
  let crypt_skip = p[5].to_int()
  let default_is_protected = p[6].to_int()
  let default_per_sample_iv_size = p[7].to_int()
  let default_kid = p[8:24].to_owned()
  let default_constant_iv = if default_is_protected == 1 &&
    default_per_sample_iv_size == 0 &&
    p.length() > 24 {
    let iv_len = p[24].to_int()
    p[25:25 + iv_len].to_owned()
  } else {
    Bytes::make(0, 0)
  }
  {
    default_crypt_byte_block: (crypt_skip >> 4) & 0x0F,
    default_skip_byte_block: crypt_skip & 0x0F,
    default_is_protected,
    default_per_sample_iv_size,
    default_kid,
    default_constant_iv,
  }
}

///|
pub fn Tenc::encode(self : Tenc) -> Bytes {
  let body = @buffer.Buffer()
  let ver = if self.default_crypt_byte_block > 0 ||
    self.default_skip_byte_block > 0 {
    1
  } else {
    0
  }
  body.write_byte(ver.to_byte())
  body.write_bytesview(b"\x00\x00\x00\x00")
  let cs = ((self.default_crypt_byte_block & 0x0F) << 4) |
    (self.default_skip_byte_block & 0x0F)
  body.write_byte(cs.to_byte())
  body.write_byte((self.default_is_protected & 0xFF).to_byte())
  body.write_byte((self.default_per_sample_iv_size & 0xFF).to_byte())
  body.write_bytesview(self.default_kid)
  if self.default_is_protected == 1 && self.default_per_sample_iv_size == 0 {
    body.write_byte((self.default_constant_iv.length() & 0xFF).to_byte())
    body.write_bytesview(self.default_constant_iv)
  }
  Box::bytes("tenc", body.contents()).encode()
}

///|
/// Subsample entry in `senc` (Sample Encryption Box).
#derive(Eq, @debug.Debug)
pub(all) struct Subsample {
  clear_bytes : Int32
  protected_bytes : UInt32
}

///|
/// Sample entry in `senc`.
#derive(Eq, @debug.Debug)
pub(all) struct SencSample {
  iv : Bytes
  subsamples : Array[Subsample]
}

///|
/// ISO/IEC 23001-7 `senc` box.
#derive(Eq, @debug.Debug)
pub(all) struct Senc {
  samples : Array[SencSample]
}

///|
pub fn Senc::encode(self : Senc, use_subsamples~ : Bool = false) -> Bytes {
  let body = @buffer.Buffer()
  let flags = if use_subsamples { 0x02 } else { 0x00 }
  body.write_bytesview(b"\x00\x00\x00")
  body.write_byte(flags.to_byte())
  put_be32(body, self.samples.length().reinterpret_as_uint())
  for s in self.samples {
    body.write_bytesview(s.iv)
    if use_subsamples {
      let n = s.subsamples.length()
      body.write_byte(((n >> 8) & 0xFF).to_byte())
      body.write_byte((n & 0xFF).to_byte())
      for sub in s.subsamples {
        body.write_byte(((sub.clear_bytes >> 8) & 0xFF).to_byte())
        body.write_byte((sub.clear_bytes & 0xFF).to_byte())
        put_be32(body, sub.protected_bytes)
      }
    }
  }
  Box::bytes("senc", body.contents()).encode()
}

///|
/// ISO/IEC 14496-12 `saiz` (Sample Auxiliary Information Sizes Box).
#derive(Eq, @debug.Debug)
pub(all) struct Saiz {
  default_sample_info_size : Int32
  sample_sizes : Array[Int32]
}

///|
pub fn Saiz::encode(self : Saiz) -> Bytes {
  let body = @buffer.Buffer()
  body.write_bytesview(b"\x00\x00\x00\x00")
  body.write_byte((self.default_sample_info_size & 0xFF).to_byte())
  put_be32(body, self.sample_sizes.length().reinterpret_as_uint())
  if self.default_sample_info_size == 0 {
    for sz in self.sample_sizes {
      body.write_byte((sz & 0xFF).to_byte())
    }
  }
  Box::bytes("saiz", body.contents()).encode()
}

///|
/// ISO/IEC 14496-12 `saio` (Sample Auxiliary Information Offsets Box).
#derive(Eq, @debug.Debug)
pub(all) struct Saio {
  offsets : Array[UInt64]
}

///|
pub fn Saio::encode(self : Saio) -> Bytes {
  let body = @buffer.Buffer()
  body.write_bytesview(b"\x01\x00\x00\x00")
  put_be32(body, self.offsets.length().reinterpret_as_uint())
  for off in self.offsets {
    put_be64(body, off)
  }
  Box::bytes("saio", body.contents()).encode()
}
