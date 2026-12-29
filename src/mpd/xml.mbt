///|
/// Raised when an MPD manifest cannot be parsed.
pub(all) suberror MpdError {
  Malformed(at~ : Int32, want~ : String, got~ : String)
}

///|
pub impl Show for MpdError with fn output(self, logger) {
  match self {
    Malformed(at~, want~, got~) =>
      logger.write_string("mpd malformed at \{at}: want \{want}, got \{got}")
  }
}

///|
/// Thin adapter over `@moonxml.Element` preserving MPD local-name lookup.
priv struct Element {
  name : String
  attributes : Array[(String, String)]
  children : Array[Element]
  text : String
}

///|
fn element(name : String, attributes : Array[(String, String)]) -> Element {
  { name, attributes, children: [], text: "", }
}

///|
fn text_element(name : String, text : String) -> Element {
  { name, attributes: [], children: [], text, }
}

///|
fn local_name(name : StringView) -> StringView {
  let s = @moonxml.local_of(name.to_owned())
  match s[:].rev_find(":") {
    Some(at) => s[at + 1:]
    None => s[:]
  }
}

///|
fn Element::is_named(self : Element, name : StringView) -> Bool {
  local_name(self.name[:]) == local_name(name)
}

///|
fn Element::attribute(self : Element, name : StringView) -> String? {
  let target = local_name(name)
  for pair in self.attributes {
    if local_name(pair.0[:]) == target {
      return Some(pair.1)
    }
  }
  None
}

///|
fn Element::text_of(self : Element, name : StringView) -> String {
  self.attribute(name).unwrap_or("")
}

///|
fn Element::child(self : Element, name : StringView) -> Element? {
  for child in self.children {
    if child.is_named(name) {
      return Some(child)
    }
  }
  None
}

///|
fn Element::children_of(self : Element, name : StringView) -> Array[Element] {
  let out : Array[Element] = []
  for child in self.children {
    if child.is_named(name) {
      out.push(child)
    }
  }
  out
}

///|
fn Element::content(self : Element) -> String {
  self.text
}

///|
fn from_xml_element(el : @moonxml.Element) -> Element {
  let children : Array[Element] = []
  let text = StringBuilder()
  for node in el.children {
    match node {
      @moonxml.Node::ElementNode(child) =>
        children.push(from_xml_element(child))
      @moonxml.Node::TextNode(s) | @moonxml.Node::CDataNode(s) =>
        text.write_string(s)
      _ => ()
    }
  }
  {
    name: el.name,
    attributes: el.attrs.copy(),
    children,
    text: text.to_string(),
  }
}

///|
fn to_xml_element(el : Element) -> @moonxml.Element {
  let nodes : Array[@moonxml.Node] = []
  if el.text.length() > 0 {
    nodes.push(@moonxml.Node::TextNode(el.text))
  }
  for child in el.children {
    nodes.push(@moonxml.Node::ElementNode(to_xml_element(child)))
  }
  @moonxml.Element::new(
    el.name,
    attrs=el.attributes.copy(),
    children=nodes,
    closed=true,
  )
}

///|
fn parse_document(input : StringView) -> Element raise MpdError {
  let doc = @xml.loads(input.to_owned()) catch {
    e => raise Malformed(at=0, want="valid XML", got=e.to_string())
  }
  match doc.document_element() {
    Some(root) => from_xml_element(root)
    None => raise Malformed(at=0, want="an MPD root element", got="empty")
  }
}

///|
fn render(root : Element) -> String {
  let style = @moonxml.WriteStyle::resolve(indent=2, xml_decl=true)
  @write.pretty_xml(@moonxml.Node::ElementNode(to_xml_element(root)), style~)
}
