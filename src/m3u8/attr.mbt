///|
/// Split on LF, CRLF or a lone CR, and drop the byte order mark a text editor
/// may have put in front.
fn split_lines(text : StringView) -> Array[StringView] {
  let mut body = text
  if body.length() > 0 && body[0] == '\u{FEFF}' {
    body = body[1:]
  }
  let out : Array[StringView] = []
  let n = body.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    let c = body[i]
    if c == '\n' || c == '\r' {
      out.push(body[start:i])
      if c == '\r' && i + 1 < n && body[i + 1] == '\n' {
        i = i + 1
      }
      start = i + 1
    }
    i = i + 1
  }
  if start < n {
    out.push(body[start:])
  }
  out
}

///|
/// One attribute: its name, its value without quotes, and the text it was read
/// from. The third is what an attribute this release does not model is written
/// back as, so that a document with an extension attribute survives a rewrite
/// without this package having to guess how that attribute is quoted.
priv struct Attr {
  name : String
  value : String
  text : String
}

///|
/// The attribute list of a tag, `NAME=value,NAME="value"`.
fn parse_attrs(text : StringView) -> Array[Attr] {
  let out : Array[Attr] = []
  let n = text.length()
  let mut i = 0
  while i < n {
    while i < n && (text[i] == ',' || text[i] == ' ' || text[i] == '\t') {
      i = i + 1
    }
    if i >= n {
      break
    }
    let name_start = i
    while i < n && text[i] != '=' && text[i] != ',' {
      i = i + 1
    }
    let name = text[name_start:i].trim().to_owned()
    if i >= n || text[i] != '=' {
      if name.length() > 0 {
        out.push({ name, value: "", text: name, })
      }
      continue
    }
    i = i + 1
    let value : String = if i < n && text[i] == '"' {
      i = i + 1
      let value_start = i
      while i < n && text[i] != '"' {
        i = i + 1
      }
      let value = text[value_start:i].to_owned()
      if i < n {
        i = i + 1
      }
      value
    } else {
      let value_start = i
      while i < n && text[i] != ',' {
        i = i + 1
      }
      text[value_start:i].trim().to_owned()
    }
    out.push({ name, value, text: text[name_start:i].trim().to_owned(), })
  }
  out
}

///|
/// An attribute list, with the line number to blame when one of them is wrong.
priv struct Attrs {
  pairs : Array[Attr]
  line : Int32
  raw : String
}

///|
fn Attrs::of(text : StringView, line : Int32) -> Attrs {
  { pairs: parse_attrs(text), line, raw: text.trim().to_owned(), }
}

///|
fn Attrs::find(self : Attrs, name : StringView) -> String? {
  for pair in self.pairs {
    if pair.name[:] == name {
      return Some(pair.value)
    }
  }
  None
}

///|
fn Attrs::has(self : Attrs, name : StringView) -> Bool {
  self.find(name) != None
}

///|
fn Attrs::yes(self : Attrs, name : StringView) -> Bool {
  match self.find(name) {
    Some(value) => value == "YES"
    None => false
  }
}

///|
fn Attrs::int(self : Attrs, name : StringView) -> Int32? raise PlaylistError {
  match self.find(name) {
    None => None
    Some(value) =>
      Some(@string.parse_int(value)) catch {
        _ =>
          raise Malformed(
            at=self.line,
            want="a decimal integer in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn Attrs::int64(self : Attrs, name : StringView) -> Int64? raise PlaylistError {
  match self.find(name) {
    None => None
    Some(value) =>
      Some(@string.parse_int64(value)) catch {
        _ =>
          raise Malformed(
            at=self.line,
            want="a decimal integer in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn Attrs::double(
  self : Attrs,
  name : StringView,
) -> Double? raise PlaylistError {
  match self.find(name) {
    None => None
    Some(value) =>
      Some(@string.parse_double(value)) catch {
        _ =>
          raise Malformed(
            at=self.line,
            want="a decimal number in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn Attrs::resolution(
  self : Attrs,
  name : StringView,
) -> Resolution? raise PlaylistError {
  match self.find(name) {
    None => None
    Some(value) =>
      match split_once(value[:], 'x') {
        None =>
          raise Malformed(
            at=self.line,
            want="WIDTHxHEIGHT in " + name.to_owned(),
            got=value,
          )
        Some((width, height)) =>
          Some(
            Resolution::new(@string.parse_int(width), @string.parse_int(height)),
          ) catch {
            _ =>
              raise Malformed(
                at=self.line,
                want="WIDTHxHEIGHT in " + name.to_owned(),
                got=value,
              )
          }
      }
  }
}

///|
/// The part of `text` before the first `sep`, and the part after it.
fn split_once(text : StringView, sep : Int32) -> (StringView, StringView)? {
  for i = 0; i < text.length(); i = i + 1 {
    if text[i].to_int() == sep {
      return Some((text[:i], text[i + 1:]))
    }
  }
  None
}

///|
/// What follows a tag name, for the tags whose body is not an attribute list.
fn tag_body(line : StringView, tag : StringView) -> StringView {
  line[tag.length():]
}

///|
/// The value of a tag that carries one bare value, `#EXT-X-VERSION:3`.
fn tag_value(line : StringView, tag : StringView) -> StringView? {
  if line.length() > tag.length() && line.has_prefix(tag) {
    Some(line[tag.length():].trim())
  } else {
    None
  }
}

///|
/// A number in a tag that carries one bare value.
fn bare_int(
  line : StringView,
  tag : StringView,
  at : Int32,
) -> Int32 raise PlaylistError {
  match tag_value(line, tag) {
    None => raise Malformed(at~, want=tag.to_owned(), got=line.to_owned())
    Some(value) =>
      @string.parse_int(value) catch {
        _ =>
          raise Malformed(
            at~,
            want="a decimal integer after " + tag.to_owned(),
            got=value.to_owned(),
          )
      }
  }
}

///|
/// The bytes a `ByteRange` was written from, `n@o`.
fn parse_byte_range(
  text : StringView,
  line : Int32,
) -> ByteRange raise PlaylistError {
  match split_once(text.trim(), 0x40) {
    None =>
      ByteRange::new(@string.parse_int64(text.trim())) catch {
        _ =>
          raise Malformed(at=line, want="LENGTH[@OFFSET]", got=text.to_owned())
      }
    Some((length, offset)) =>
      ByteRange::new(
        @string.parse_int64(length),
        offset=@string.parse_int64(offset),
      ) catch {
        _ =>
          raise Malformed(at=line, want="LENGTH[@OFFSET]", got=text.to_owned())
      }
  }
}

///|
/// The attributes no field of the model reads, kept in the order and the form
/// they came in.
fn leftovers(attrs : Attrs, known : Array[StringView]) -> Array[String] {
  let out : Array[String] = []
  for pair in attrs.pairs {
    let mut seen = false
    for name in known {
      if pair.name[:] == name {
        seen = true
      }
    }
    if !seen {
      out.push(pair.text)
    }
  }
  out
}

///|
fn take_start(attrs : Attrs) -> Start raise PlaylistError {
  let time_offset = match attrs.double("TIME-OFFSET") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="TIME-OFFSET in #EXT-X-START",
        got=attrs.raw,
      )
  }
  { time_offset, precise: attrs.yes("PRECISE"), }
}

///|
fn take_key(attrs : Attrs) -> Key raise PlaylistError {
  let cipher = match attrs.find("METHOD") {
    Some(value) => Cipher::of(value[:])
    None =>
      raise Malformed(at=attrs.line, want="METHOD in #EXT-X-KEY", got=attrs.raw)
  }
  {
    cipher,
    uri: attrs.find("URI"),
    iv: attrs.find("IV"),
    key_format: attrs.find("KEYFORMAT"),
    key_format_versions: attrs.find("KEYFORMATVERSIONS"),
    extra: leftovers(attrs, [
      "METHOD", "URI", "IV", "KEYFORMAT", "KEYFORMATVERSIONS",
    ]),
  }
}

///|
fn take_map(attrs : Attrs) -> InitSection raise PlaylistError {
  let uri = match attrs.find("URI") {
    Some(value) => value
    None =>
      raise Malformed(at=attrs.line, want="URI in #EXT-X-MAP", got=attrs.raw)
  }
  let byte_range = match attrs.find("BYTERANGE") {
    Some(value) => Some(parse_byte_range(value[:], attrs.line))
    None => None
  }
  { uri, byte_range, }
}

///|
fn take_part(attrs : Attrs) -> Part raise PlaylistError {
  let uri = match attrs.find("URI") {
    Some(value) => value
    None =>
      raise Malformed(at=attrs.line, want="URI in #EXT-X-PART", got=attrs.raw)
  }
  let duration = match attrs.double("DURATION") {
    Some(value) => value
    None =>
      raise Malformed(
        at=attrs.line,
        want="DURATION in #EXT-X-PART",
        got=attrs.raw,
      )
  }
  let byte_range = match attrs.find("BYTERANGE") {
    Some(value) => Some(parse_byte_range(value[:], attrs.line))
    None => None
  }
  {
    uri,
    duration,
    independent: attrs.yes("INDEPENDENT"),
    byte_range,
    gap: attrs.yes("GAP"),
  }
}
