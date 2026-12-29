///|
/// W3C TTML / IMSC1 timed text document backed by `@moonxml`.
#derive(Eq, @debug.Debug)
pub(all) struct Ttml {
  lang : String?
  cues : Array[Cue]
}

///|
pub fn Ttml::new(cues~ : Array[Cue] = [], lang? : String) -> Ttml {
  { lang, cues, }
}

///|
fn parse_ttml_time(s : StringView) -> Int64 raise @spec.MediaError {
  let clean = s.trim()
  if clean.has_suffix("s") {
    let sec = @string.parse_double(clean[:clean.length() - 1]) catch {
      _ => raise @spec.MediaError::Invalid(why="bad TTML seconds time")
    }
    (sec * 1000.0).to_int64()
  } else {
    parse_vtt_time(clean)
  }
}

///|
fn attr_local(el : @moonxml.Element, target : StringView) -> String? {
  for pair in el.attrs {
    if @moonxml.local_of(pair.0)[:] == target {
      return Some(pair.1)
    }
  }
  None
}

///|
fn collect_p(
  el : @moonxml.Element,
  out : Array[Cue],
) -> Unit raise @spec.MediaError {
  let lname = @moonxml.local_of(el.name)
  if lname == "p" {
    let begin_s = attr_local(el, "begin").unwrap_or("00:00:00.000")
    let end_s = attr_local(el, "end").unwrap_or("00:00:00.000")
    let start_ms = parse_ttml_time(begin_s[:])
    let end_ms = parse_ttml_time(end_s[:])
    out.push({
      id: attr_local(el, "id"),
      start_ms,
      end_ms,
      settings: "",
      text: el.text().trim().to_owned(),
    })
    return
  }
  for child in el.child_elements() {
    collect_p(child, out)
  }
}

///|
/// Parse a W3C TTML / IMSC1 XML document via `@moonxml`.
pub fn Ttml::parse(input : StringView) -> Ttml raise @spec.MediaError {
  let doc = @xml.loads(input.to_owned()) catch {
    e => raise @spec.MediaError::Invalid(why="TTML XML error: " + e.to_string())
  }
  let root = match doc.document_element() {
    Some(r) => r
    None => raise @spec.MediaError::Invalid(why="empty TTML document")
  }
  let lang = attr_local(root, "lang")
  let cues : Array[Cue] = []
  collect_p(root, cues)
  { lang, cues, }
}

///|
/// Encode a `Ttml` document as formatted XML via `@moonxml/write`.
pub fn Ttml::encode(self : Ttml) -> String {
  let p_nodes : Array[@moonxml.Node] = []
  for c in self.cues {
    let attrs : Array[(String, String)] = [
      ("begin", format_vtt_time(c.start_ms)),
      ("end", format_vtt_time(c.end_ms)),
    ]
    match c.id {
      Some(id) => attrs.push(("xml:id", id))
      None => ()
    }
    let p = @moonxml.Element::new(
      "p",
      attrs~,
      children=[@moonxml.Node::TextNode(c.text)],
      closed=true,
    )
    p_nodes.push(@moonxml.Node::ElementNode(p))
  }
  let div = @moonxml.Element::new("div", children=p_nodes, closed=true)
  let body = @moonxml.Element::new(
    "body",
    children=[@moonxml.Node::ElementNode(div)],
    closed=true,
  )
  let tt_attrs : Array[(String, String)] = [
    ("xmlns", "http://www.w3.org/ns/ttml"),
  ]
  match self.lang {
    Some(l) => tt_attrs.push(("xml:lang", l))
    None => ()
  }
  let tt = @moonxml.Element::new(
    "tt",
    attrs=tt_attrs,
    children=[@moonxml.Node::ElementNode(body)],
    closed=true,
  )
  let style = @moonxml.WriteStyle::resolve(indent=2, xml_decl=true)
  @write.pretty_xml(@moonxml.Node::ElementNode(tt), style~)
}

///|
/// Encode a TTML document as an ISO/IEC 14496-30 `stpp` XML sample payload.
pub fn encode_stpp_sample(ttml : Ttml) -> Bytes {
  @utf8.encode(ttml.encode()[:])
}
