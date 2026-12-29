///|
/// Guard limits protecting container and manifest parsers against malformed bombs.
#derive(Eq, @debug.Debug)
pub(all) struct Limits {
  max_box_depth : Int32
  max_samples : Int32
  max_tracks : Int32
  max_packet_bytes : Int32
  max_manifest_items : Int32
}

///|
pub fn Limits::default() -> Limits {
  {
    max_box_depth: 32,
    max_samples: 1000000,
    max_tracks: 256,
    max_packet_bytes: 67108864,
    max_manifest_items: 100000,
  }
}

///|
/// Three-layer resolution (`Preset < Config < Flat`) via `@moonknob.Merge`.
#callsite(autofill(loc))
pub fn Limits::resolve(
  base? : Limits,
  max_box_depth? : Int32,
  max_samples? : Int32,
  max_tracks? : Int32,
  max_packet_bytes? : Int32,
  max_manifest_items? : Int32,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
  clash~ : @moonknob.OnClash[Limits] = @moonknob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> Limits {
  let preset = Limits::default()
  let cfg = base.unwrap_or(preset)
  let m = @moonknob.Merge::new(wins)
  let merged : Limits = {
    max_box_depth: m.pick("max_box_depth", cfg.max_box_depth, max_box_depth),
    max_samples: m.pick("max_samples", cfg.max_samples, max_samples),
    max_tracks: m.pick("max_tracks", cfg.max_tracks, max_tracks),
    max_packet_bytes: m.pick(
      "max_packet_bytes",
      cfg.max_packet_bytes,
      max_packet_bytes,
    ),
    max_manifest_items: m.pick(
      "max_manifest_items",
      cfg.max_manifest_items,
      max_manifest_items,
    ),
  }
  m.settle(clash, cfg, merged, "moonmedia.Limits", loc~)
}

///|
pub fn Limits::check(
  name : String,
  got : Int32,
  limit : Int32,
) -> Unit raise MediaError {
  if got < 0 || got > limit {
    raise MediaError::LimitExceeded(name~, limit~, got~)
  }
}

///|
pub fn Limits::check_box_depth(
  self : Limits,
  depth : Int32,
) -> Unit raise MediaError {
  Limits::check("max_box_depth", depth, self.max_box_depth)
}

///|
pub fn Limits::check_samples(
  self : Limits,
  count : Int32,
) -> Unit raise MediaError {
  Limits::check("max_samples", count, self.max_samples)
}

///|
pub fn Limits::check_tracks(
  self : Limits,
  count : Int32,
) -> Unit raise MediaError {
  Limits::check("max_tracks", count, self.max_tracks)
}

///|
pub fn Limits::check_packet_bytes(
  self : Limits,
  len : Int32,
) -> Unit raise MediaError {
  Limits::check("max_packet_bytes", len, self.max_packet_bytes)
}

///|
pub fn Limits::check_manifest_items(
  self : Limits,
  count : Int32,
) -> Unit raise MediaError {
  Limits::check("max_manifest_items", count, self.max_manifest_items)
}
