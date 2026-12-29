///|
/// Where playback should start, `EXT-X-START` (RFC 8216 §4.3.5.2).
#derive(Eq, @debug.Debug)
pub(all) struct Start {
  mut time_offset : Double
  mut precise : Bool
}

///|
/// Start `time_offset` seconds from the beginning.
pub fn Start::new(time_offset : Double, precise? : Bool) -> Start {
  { time_offset, precise: precise.unwrap_or(false), }
}

///|
/// The reload advice a low-latency server gives, `EXT-X-SERVER-CONTROL`
/// (RFC 8216bis §4.4.3.8).
#derive(Eq, @debug.Debug)
pub(all) struct ServerControl {
  mut can_skip_until : Double?
  mut can_skip_date_ranges : Bool
  mut hold_back : Double?
  mut part_hold_back : Double?
  mut can_block_reload : Bool
  mut extra : Array[String]
}

///|
/// The reload advice with nothing set.
pub fn ServerControl::new() -> ServerControl {
  {
    can_skip_until: None,
    can_skip_date_ranges: false,
    hold_back: None,
    part_hold_back: None,
    can_block_reload: false,
    extra: [],
  }
}

///|
/// What to fetch next before it is listed, `EXT-X-PRELOAD-HINT`
/// (RFC 8216bis §4.4.4.10).
#derive(Eq, @debug.Debug)
pub(all) struct PreloadHint {
  mut kind : String
  mut uri : String
  mut byte_range : ByteRange?
  mut start : Int64?
  mut extra : Array[String]
}

///|
/// A hint that `uri` will hold the next `kind` (`PART` or `MAP`).
pub fn PreloadHint::new(
  kind : String,
  uri : String,
  byte_range? : ByteRange,
  start? : Int64,
) -> PreloadHint {
  { kind, uri, byte_range, start, extra: [], }
}

///|
/// How far along a sibling rendition is, `EXT-X-RENDITION-REPORT`
/// (RFC 8216bis §4.4.4.11).
#derive(Eq, @debug.Debug)
pub(all) struct RenditionReport {
  mut uri : String
  mut last_msn : Int64?
  mut last_part : Int32?
  mut extra : Array[String]
}

///|
/// A report on the rendition at `uri`.
pub fn RenditionReport::new(
  uri : String,
  last_msn? : Int64,
  last_part? : Int32,
) -> RenditionReport {
  { uri, last_msn, last_part, extra: [], }
}

///|
/// A wall-clock interval the stream marks, `EXT-X-DATERANGE`
/// (RFC 8216 §4.3.2.7).
#derive(Eq, @debug.Debug)
pub(all) struct DateRange {
  mut id : String
  mut class_ : String?
  mut start_date : String?
  mut end_date : String?
  mut duration : Double?
  mut planned_duration : Double?
  mut scte35_cmd : String?
  mut scte35_out : String?
  mut scte35_in : String?
  mut end_on_next : Bool
  mut extra : Array[String]
}

///|
/// The interval named `id`.
pub fn DateRange::new(id : String, start_date? : String) -> DateRange {
  {
    id,
    class_: None,
    start_date,
    end_date: None,
    duration: None,
    planned_duration: None,
    scte35_cmd: None,
    scte35_out: None,
    scte35_in: None,
    end_on_next: false,
    extra: [],
  }
}

///|
/// A variable the playlist defines, `EXT-X-DEFINE` (RFC 8216bis §4.4.2.3).
#derive(Eq, @debug.Debug)
pub(all) struct Define {
  mut name : String?
  mut value : String?
  mut import_ : String?
  mut queryparam : String?
}

///|
/// A variable set to `value`.
pub fn Define::new(name : String, value : String) -> Define {
  { name: Some(name), value: Some(value), import_: None, queryparam: None, }
}

///|
/// Why a playlist could not be read.
///
/// `at` is the line the parser stopped on, counting from one; `got` is what was
/// there and `want` what the grammar allows.
pub(all) suberror PlaylistError {
  Malformed(at~ : Int32, want~ : String, got~ : String)
}

///|
/// The one-line account of a failure.
pub extend PlaylistError with Show::{to_string, output}

///|
pub impl Show for PlaylistError with fn output(self, logger) {
  let Malformed(at~, want~, got~) = self
  logger.write_string(
    "line " + at.to_string() + ": want " + want + ", got " + got,
  )
}

///|
fn take_server_control(attrs : Attrs) -> ServerControl raise PlaylistError {
  {
    can_skip_until: attrs.double("CAN-SKIP-UNTIL"),
    can_skip_date_ranges: attrs.yes("CAN-SKIP-DATERANGES"),
    hold_back: attrs.double("HOLD-BACK"),
    part_hold_back: attrs.double("PART-HOLD-BACK"),
    can_block_reload: attrs.yes("CAN-BLOCK-RELOAD"),
    extra: leftovers(attrs, [
      "CAN-SKIP-UNTIL", "CAN-SKIP-DATERANGES", "HOLD-BACK", "PART-HOLD-BACK", "CAN-BLOCK-RELOAD",
    ]),
  }
}

///|
fn take_preload_hint(attrs : Attrs) -> PreloadHint raise PlaylistError {
  let kind = match attrs.find("TYPE") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="TYPE in #EXT-X-PRELOAD-HINT",
        got=attrs.raw,
      )
  }
  let uri = match attrs.find("URI") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="URI in #EXT-X-PRELOAD-HINT",
        got=attrs.raw,
      )
  }
  let byte_range = match attrs.find("BYTERANGE") {
    Some(value) => Some(parse_byte_range(value[:], attrs.line))
    None => None
  }
  {
    kind,
    uri,
    byte_range,
    start: attrs.int64("BYTERANGE-START"),
    extra: leftovers(attrs, ["TYPE", "URI", "BYTERANGE", "BYTERANGE-START"]),
  }
}

///|
fn take_rendition_report(attrs : Attrs) -> RenditionReport raise PlaylistError {
  let uri = match attrs.find("URI") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="URI in #EXT-X-RENDITION-REPORT",
        got=attrs.raw,
      )
  }
  {
    uri,
    last_msn: attrs.int64("LAST-MSN"),
    last_part: attrs.int("LAST-PART"),
    extra: leftovers(attrs, ["URI", "LAST-MSN", "LAST-PART"]),
  }
}

///|
fn take_date_range(attrs : Attrs) -> DateRange raise PlaylistError {
  let id = match attrs.find("ID") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="ID in #EXT-X-DATERANGE",
        got=attrs.raw,
      )
  }
  {
    id,
    class_: attrs.find("CLASS"),
    start_date: attrs.find("START-DATE"),
    end_date: attrs.find("END-DATE"),
    duration: attrs.double("DURATION"),
    planned_duration: attrs.double("PLANNED-DURATION"),
    scte35_cmd: attrs.find("SCTE35-CMD"),
    scte35_out: attrs.find("SCTE35-OUT"),
    scte35_in: attrs.find("SCTE35-IN"),
    end_on_next: attrs.yes("END-ON-NEXT"),
    extra: leftovers(attrs, [
      "ID", "CLASS", "START-DATE", "END-DATE", "DURATION", "PLANNED-DURATION", "SCTE35-CMD",
      "SCTE35-OUT", "SCTE35-IN", "END-ON-NEXT",
    ]),
  }
}

///|
fn take_define(attrs : Attrs) -> Define raise PlaylistError {
  if !attrs.has("NAME") && !attrs.has("IMPORT") && !attrs.has("QUERYPARAM") {
    raise Malformed(
      at=attrs.line,
      want="NAME, IMPORT or QUERYPARAM in #EXT-X-DEFINE",
      got=attrs.raw,
    )
  }
  {
    name: attrs.find("NAME"),
    value: attrs.find("VALUE"),
    import_: attrs.find("IMPORT"),
    queryparam: attrs.find("QUERYPARAM"),
  }
}

///|
fn take_session_data(attrs : Attrs) -> SessionData raise PlaylistError {
  let data_id = match attrs.find("DATA-ID") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="DATA-ID in #EXT-X-SESSION-DATA",
        got=attrs.raw,
      )
  }
  if !attrs.has("VALUE") && !attrs.has("URI") {
    raise Malformed(
      at=attrs.line,
      want="VALUE or URI in #EXT-X-SESSION-DATA",
      got=attrs.raw,
    )
  }
  {
    data_id,
    value: attrs.find("VALUE"),
    uri: attrs.find("URI"),
    language: attrs.find("LANGUAGE"),
    extra: leftovers(attrs, ["DATA-ID", "VALUE", "URI", "LANGUAGE"]),
  }
}

///|
/// Substitute `{$var}` references using `#EXT-X-DEFINE` entries.
pub fn substitute_defines(text : StringView, defines : Array[Define]) -> String {
  let mut out = text.to_owned()
  for d in defines {
    match (d.name, d.value) {
      (Some(name), Some(val)) =>
        out = out.replace_all(old="{$\{name}}", new=val)
      _ => ()
    }
  }
  out
}

///|
fn start_attrs(start : Start) -> Array[String] {
  let out : Array[String] = [double_attr("TIME-OFFSET", start.time_offset)]
  if start.precise {
    out.push(attr("PRECISE", "YES"))
  }
  out
}

///|
fn server_control_attrs(c : ServerControl) -> Array[String] {
  let out : Array[String] = []
  push_opt_dbl(out, "CAN-SKIP-UNTIL", c.can_skip_until)
  if c.can_skip_date_ranges {
    out.push(attr("CAN-SKIP-DATERANGES", "YES"))
  }
  push_opt_dbl(out, "HOLD-BACK", c.hold_back)
  push_opt_dbl(out, "PART-HOLD-BACK", c.part_hold_back)
  if c.can_block_reload {
    out.push(attr("CAN-BLOCK-RELOAD", "YES"))
  }
  for f in c.extra {
    out.push(f)
  }
  out
}

///|
fn preload_hint_attrs(h : PreloadHint) -> Array[String] {
  let out : Array[String] = [attr("TYPE", h.kind), quoted("URI", h.uri)]
  match h.start {
    Some(v) => out.push(int64_attr("BYTERANGE-START", v))
    None => ()
  }
  match h.byte_range {
    Some(br) => {
      match br.offset {
        Some(o) => out.push(int64_attr("BYTERANGE-START", o))
        None => ()
      }
      out.push(int64_attr("BYTERANGE-LENGTH", br.length))
    }
    None => ()
  }
  for f in h.extra {
    out.push(f)
  }
  out
}

///|
fn rendition_report_attrs(r : RenditionReport) -> Array[String] {
  let out : Array[String] = [quoted("URI", r.uri)]
  match r.last_msn {
    Some(v) => out.push(int64_attr("LAST-MSN", v))
    None => ()
  }
  push_opt_int(out, "LAST-PART", r.last_part)
  for f in r.extra {
    out.push(f)
  }
  out
}

///|
fn date_range_attrs(r : DateRange) -> Array[String] {
  let out : Array[String] = [quoted("ID", r.id)]
  push_opt_str(out, "CLASS", r.class_)
  push_opt_str(out, "START-DATE", r.start_date)
  push_opt_str(out, "END-DATE", r.end_date)
  push_opt_dbl(out, "DURATION", r.duration)
  push_opt_dbl(out, "PLANNED-DURATION", r.planned_duration)
  if r.end_on_next {
    out.push(attr("END-ON-NEXT", "YES"))
  }
  push_opt_str(out, "SCTE35-CMD", r.scte35_cmd, quote=false)
  push_opt_str(out, "SCTE35-OUT", r.scte35_out, quote=false)
  push_opt_str(out, "SCTE35-IN", r.scte35_in, quote=false)
  for f in r.extra {
    out.push(f)
  }
  out
}

///|
fn define_attrs(d : Define) -> Array[String] {
  let out : Array[String] = []
  push_opt_str(out, "NAME", d.name)
  push_opt_str(out, "VALUE", d.value)
  push_opt_str(out, "IMPORT", d.import_)
  push_opt_str(out, "QUERYPARAM", d.queryparam)
  out
}
