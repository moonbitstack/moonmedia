///|
/// A single timed subtitle cue (millisecond timestamps).
#derive(Eq, @debug.Debug)
pub(all) struct Cue {
  id : String?
  start_ms : Int64
  end_ms : Int64
  settings : String
  text : String
}

///|
/// W3C WebVTT subtitle document.
#derive(Eq, @debug.Debug)
pub(all) struct WebVtt {
  styles : Array[String]
  regions : Array[String]
  cues : Array[Cue]
}

///|
pub fn WebVtt::new(
  cues~ : Array[Cue] = [],
  styles~ : Array[String] = [],
  regions~ : Array[String] = [],
) -> WebVtt {
  { styles, regions, cues, }
}

///|
/// Parse a WebVTT timestamp (`HH:MM:SS.mmm` or `MM:SS.mmm`) to milliseconds.
pub fn parse_vtt_time(s : StringView) -> Int64 raise @spec.MediaError {
  let clean = s.trim()
  let dot = match clean.find(".") {
    Some(i) => i
    None => raise @spec.MediaError::Invalid(why="missing '.' in WebVTT time")
  }
  let ms = @string.parse_int64(clean[dot + 1:]) catch {
    _ => raise @spec.MediaError::Invalid(why="bad milliseconds in WebVTT time")
  }
  let hms = clean[:dot].split(":").collect()
  if hms.length() == 3 {
    let h = @string.parse_int64(hms[0]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad hours in WebVTT time")
    }
    let m = @string.parse_int64(hms[1]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad minutes in WebVTT time")
    }
    let sec = @string.parse_int64(hms[2]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad seconds in WebVTT time")
    }
    ((h * 60L + m) * 60L + sec) * 1000L + ms
  } else if hms.length() == 2 {
    let m = @string.parse_int64(hms[0]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad minutes in WebVTT time")
    }
    let sec = @string.parse_int64(hms[1]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad seconds in WebVTT time")
    }
    (m * 60L + sec) * 1000L + ms
  } else {
    raise @spec.MediaError::Invalid(why="invalid WebVTT timestamp format")
  }
}

///|
fn pad(n : Int64, width : Int32) -> String {
  let s = n.to_string()
  if s.length() >= width {
    return s
  }
  let out = StringBuilder()
  for _ in 0..<(width - s.length()) {
    out.write_char('0')
  }
  out.write_string(s)
  out.to_string()
}

///|
/// Format milliseconds as `HH:MM:SS.mmm`.
pub fn format_vtt_time(ms : Int64) -> String {
  let safe = if ms < 0L { 0L } else { ms }
  let millis = safe % 1000L
  let total_s = safe / 1000L
  let sec = total_s % 60L
  let total_m = total_s / 60L
  let min = total_m % 60L
  let hr = total_m / 60L
  "\{pad(hr, 2)}:\{pad(min, 2)}:\{pad(sec, 2)}.\{pad(millis, 3)}"
}

///|
/// Parse a W3C WebVTT document.
pub fn WebVtt::parse(input : StringView) -> WebVtt raise @spec.MediaError {
  let text = input.to_owned().replace_all(old="\r\n", new="\n")
  let lines = text[:].split("\n").collect()
  if lines.length() == 0 || !lines[0].has_prefix("WEBVTT") {
    raise @spec.MediaError::Invalid(why="missing WEBVTT header")
  }
  let styles : Array[String] = []
  let regions : Array[String] = []
  let cues : Array[Cue] = []
  let mut i = 1
  while i < lines.length() {
    let line = lines[i].trim()
    if line == "" {
      i += 1
      continue
    }
    if line == "STYLE" {
      let sb = StringBuilder()
      i += 1
      while i < lines.length() && lines[i].trim() != "" {
        sb.write_string(lines[i].to_owned())
        sb.write_char('\n')
        i += 1
      }
      styles.push(sb.to_string().trim().to_owned())
      continue
    }
    if line.has_prefix("REGION") {
      let sb = StringBuilder()
      i += 1
      while i < lines.length() && lines[i].trim() != "" {
        sb.write_string(lines[i].to_owned())
        sb.write_char('\n')
        i += 1
      }
      regions.push(sb.to_string().trim().to_owned())
      continue
    }
    if line.has_prefix("NOTE") {
      while i < lines.length() && lines[i].trim() != "" {
        i += 1
      }
      continue
    }
    let mut id : String? = None
    let mut timing_line = line
    if !timing_line.contains("-->") {
      id = Some(timing_line.to_owned())
      i += 1
      if i >= lines.length() {
        break
      }
      timing_line = lines[i].trim()
    }
    let arrow = match timing_line.find("-->") {
      Some(idx) => idx
      None => {
        i += 1
        continue
      }
    }
    let start_ms = parse_vtt_time(timing_line[:arrow])
    let rest = timing_line[arrow + 3:].trim()
    let (end_str, settings) = match rest.find(" ") {
      Some(sp) => (rest[:sp], rest[sp + 1:].trim().to_owned())
      None => (rest, "")
    }
    let end_ms = parse_vtt_time(end_str)
    i += 1
    let body = StringBuilder()
    let mut first = true
    while i < lines.length() && lines[i].trim() != "" {
      if !first {
        body.write_char('\n')
      }
      body.write_string(lines[i].to_owned())
      first = false
      i += 1
    }
    cues.push({ id, start_ms, end_ms, settings, text: body.to_string(), })
  }
  { styles, regions, cues, }
}

///|
/// Encode a `WebVtt` document back to UTF-8 text.
pub fn WebVtt::encode(self : WebVtt) -> String {
  let out = StringBuilder()
  out.write_string("WEBVTT\n\n")
  for r in self.regions {
    out.write_string("REGION\n")
    out.write_string(r)
    out.write_string("\n\n")
  }
  for s in self.styles {
    out.write_string("STYLE\n")
    out.write_string(s)
    out.write_string("\n\n")
  }
  for c in self.cues {
    match c.id {
      Some(id) => {
        out.write_string(id)
        out.write_char('\n')
      }
      None => ()
    }
    out.write_string(format_vtt_time(c.start_ms))
    out.write_string(" --> ")
    out.write_string(format_vtt_time(c.end_ms))
    if c.settings.length() > 0 {
      out.write_char(' ')
      out.write_string(c.settings)
    }
    out.write_char('\n')
    out.write_string(c.text)
    out.write_string("\n\n")
  }
  out.to_string()
}

///|
/// Pack a single cue into an ISO/IEC 14496-30 `vttc` (WebVTT Cue) box.
pub fn encode_vttc(cue : Cue) -> Bytes {
  let children : Array[@mp4.Box] = []
  match cue.id {
    Some(id) => children.push(@mp4.Box::bytes("iden", @utf8.encode(id[:])))
    None => ()
  }
  if cue.settings.length() > 0 {
    children.push(@mp4.Box::bytes("sttg", @utf8.encode(cue.settings[:])))
  }
  children.push(@mp4.Box::bytes("payl", @utf8.encode(cue.text[:])))
  @mp4.Box::children("vttc", children).encode()
}

///|
/// Wrap a WebVTT sample payload into a CMAF `mdat` segment body (`wvtt`).
pub fn encode_wvtt_sample(cues : Array[Cue]) -> Bytes {
  let buf = @buffer.Buffer()
  if cues.length() == 0 {
    buf.write_bytesview(@mp4.Box::bytes("vtte", Bytes::make(0, 0)).encode())
  } else {
    for c in cues {
      buf.write_bytesview(encode_vttc(c))
    }
  }
  buf.contents()
}
