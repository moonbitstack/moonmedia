///|
/// Matroska / WebM streaming muxer implementing `@spec.Muxer`.
/// Writes an EBML header, unknown-size live `Segment`, `Info`, `Tracks`,
/// and one `Cluster` per packet (compatible with browser/live WebM).
pub struct MkvMuxer {
  doctype : String
  tracks : Array[@spec.TrackInfo]
}

///|
pub fn MkvMuxer::new(doctype~ : String = "webm") -> MkvMuxer {
  { doctype, tracks: [], }
}

///|
pub impl @spec.Muxer for MkvMuxer with fn add_track(self, info) {
  let id = if info.id > 0 { info.id } else { self.tracks.length() + 1 }
  self.tracks.push({ ..info, id, })
  id
}

///|
pub impl @spec.Muxer for MkvMuxer with fn write_header(self) {
  let out = @buffer.Buffer()
  // EBML Header
  let hdr = @buffer.Buffer()
  write_elem(hdr, id_doctype, @utf8.encode(self.doctype[:]))
  write_elem(out, id_ebml, hdr.contents())
  // Segment (unknown size for streaming)
  write_id(out, id_segment)
  write_unknown_size(out)
  // Info
  let info = @buffer.Buffer()
  let ts_buf = @buffer.Buffer()
  write_uint(ts_buf, 1000000UL)
  write_elem(info, id_timestamp_scale, ts_buf.contents())
  write_elem(out, id_info, info.contents())
  // Tracks
  let tracks_buf = @buffer.Buffer()
  for t in self.tracks {
    let te = @buffer.Buffer()
    let num = @buffer.Buffer()
    write_uint(num, t.id.to_uint64())
    write_elem(te, id_track_number, num.contents())
    let kind_byte = match t.kind {
      @spec.TrackKind::Video => 1UL
      @spec.TrackKind::Audio => 2UL
      @spec.TrackKind::Subtitle => 17UL
      @spec.TrackKind::Data => 0UL
    }
    let kt = @buffer.Buffer()
    write_uint(kt, kind_byte)
    write_elem(te, id_track_type, kt.contents())
    write_elem(te, id_codec_id, @utf8.encode(codec_to_matroska(t.codec)[:]))
    if t.extra.length() > 0 {
      write_elem(te, id_codec_private, t.extra)
    }
    if t.kind == @spec.TrackKind::Video && (t.width > 0 || t.height > 0) {
      let vb = @buffer.Buffer()
      let wb = @buffer.Buffer()
      write_uint(wb, t.width.to_uint64())
      write_elem(vb, id_pixel_width, wb.contents())
      let hb = @buffer.Buffer()
      write_uint(hb, t.height.to_uint64())
      write_elem(vb, id_pixel_height, hb.contents())
      write_elem(te, id_video, vb.contents())
    }
    if t.kind == @spec.TrackKind::Audio && t.channels > 0 {
      let ab = @buffer.Buffer()
      let cb = @buffer.Buffer()
      write_uint(cb, t.channels.to_uint64())
      write_elem(ab, id_channels, cb.contents())
      write_elem(te, id_audio, ab.contents())
    }
    write_elem(tracks_buf, id_track_entry, te.contents())
  }
  write_elem(out, id_tracks, tracks_buf.contents())
  out.contents()
}

///|
pub impl @spec.Muxer for MkvMuxer with fn write_packet(_self, pkt) {
  let cluster = @buffer.Buffer()
  let ts = @buffer.Buffer()
  write_uint(ts, pkt.pts.reinterpret_as_uint64())
  write_elem(cluster, id_timestamp, ts.contents())
  let blk = @buffer.Buffer()
  write_size(blk, pkt.track_id.to_uint64())
  blk.write_byte(b'\x00')
  blk.write_byte(b'\x00')
  blk.write_byte(if pkt.sync { b'\x80' } else { b'\x00' })
  blk.write_bytesview(pkt.data)
  write_elem(cluster, id_simple_block, blk.contents())
  let out = @buffer.Buffer()
  write_elem(out, id_cluster, cluster.contents())
  out.contents()
}

///|
pub impl @spec.Muxer for MkvMuxer with fn finish(_self) {
  Bytes::make(0, 0)
}
