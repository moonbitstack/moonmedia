///|
/// Read a DASH / LL-DASH manifest using `@moonxml`.
pub fn Manifest::parse(text : StringView) -> Manifest raise MpdError {
  let root = parse_document(text)
  if !root.is_named("MPD") {
    raise Malformed(at=0, want="an MPD element", got=root.name)
  }
  let manifest = Manifest::new(kind=Kind::of(root.text_of("type")[:]))
  manifest.profiles = optional(root, "profiles")
  manifest.min_buffer_time = seconds(root, "minBufferTime")
  manifest.duration = seconds(root, "mediaPresentationDuration")
  manifest.minimum_update_period = seconds(root, "minimumUpdatePeriod")
  manifest.time_shift_buffer_depth = seconds(root, "timeShiftBufferDepth")
  manifest.suggested_delay = seconds(root, "suggestedPresentationDelay")
  manifest.availability_start = optional(root, "availabilityStartTime")
  manifest.publish_time = optional(root, "publishTime")
  manifest.base_url = text_of_child(root, "BaseURL")
  for sd in root.children_of("ServiceDescription") {
    let id = integer(sd, "id")
    let latency = match sd.child("Latency") {
      Some(lat) =>
        Some({
          target_ms: integer64(lat, "target"),
          min_ms: integer64(lat, "min"),
          max_ms: integer64(lat, "max"),
          reference_id: integer(lat, "referenceId"),
        })
      None => None
    }
    manifest.service_descriptions.push({ id, latency, })
  }
  for ut in root.children_of("UTCTiming") {
    manifest.utc_timings.push({
      scheme_id_uri: ut.text_of("schemeIdUri"),
      value: optional(ut, "value"),
    })
  }
  for period in root.children_of("Period") {
    manifest.periods.push(read_period(period))
  }
  manifest
}

///|
fn optional(element : Element, name : StringView) -> String? {
  match element.attribute(name) {
    Some(value) if value.length() > 0 => Some(value)
    _ => None
  }
}

///|
fn seconds(element : Element, name : StringView) -> Double? raise MpdError {
  match element.attribute(name) {
    None => None
    Some(value) =>
      match parse_duration(value[:]) {
        Some(seconds) => Some(seconds)
        None =>
          raise Malformed(
            at=0,
            want="a duration in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn text_of_child(element : Element, name : StringView) -> String? {
  match element.child(name) {
    Some(child) =>
      match child.content().trim() {
        "" => None
        text => Some(text.to_owned())
      }
    None => None
  }
}

///|
fn integer(element : Element, name : StringView) -> Int32? raise MpdError {
  match element.attribute(name) {
    None => None
    Some(value) =>
      Some(@string.parse_int(value)) catch {
        _ =>
          raise Malformed(
            at=0,
            want="an integer in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn integer64(element : Element, name : StringView) -> Int64? raise MpdError {
  match element.attribute(name) {
    None => None
    Some(value) =>
      Some(@string.parse_int64(value)) catch {
        _ =>
          raise Malformed(
            at=0,
            want="an integer in " + name.to_owned(),
            got=value,
          )
      }
  }
}

///|
fn double_attr(element : Element, name : StringView) -> Double? {
  match element.attribute(name) {
    None => None
    Some(value) => Some(@string.parse_double(value)) catch { _ => None }
  }
}

///|
fn bool_attr(element : Element, name : StringView) -> Bool? {
  match optional(element, name) {
    Some(value) => Some(value == "true")
    None => None
  }
}

///|
fn rate(element : Element, name : StringView) -> Double? {
  match element.attribute(name) {
    None => None
    Some(value) =>
      match value[:].find("/") {
        Some(at) =>
          try {
            let num = @string.parse_double(value[:at])
            let den = @string.parse_double(value[at + 1:])
            if den == 0.0 {
              None
            } else {
              Some(num / den)
            }
          } catch {
            _ => None
          }
        None => Some(@string.parse_double(value)) catch { _ => None }
      }
  }
}

///|
fn read_period(element : Element) -> Period raise MpdError {
  let period = Period::new()
  period.id = optional(element, "id")
  period.start = seconds(element, "start")
  period.duration = seconds(element, "duration")
  period.base_url = text_of_child(element, "BaseURL")
  period.protection = read_protection(element)
  period.template = read_template(element)
  period.segment_list = read_segment_list(element)
  period.segment_base = read_segment_base(element, "SegmentBase")
  for es in element.children_of("EventStream") {
    let stream : EventStream = {
      scheme_id_uri: es.text_of("schemeIdUri"),
      value: optional(es, "value"),
      timescale: integer64(es, "timescale"),
      events: [],
    }
    for ev in es.children_of("Event") {
      stream.events.push({
        presentation_time: integer64(ev, "presentationTime"),
        duration: integer64(ev, "duration"),
        id: optional(ev, "id"),
        message_data: optional(ev, "messageData"),
      })
    }
    period.event_streams.push(stream)
  }
  for adaptation in element.children_of("AdaptationSet") {
    period.adaptations.push(read_adaptation(adaptation))
  }
  period
}

///|
fn read_adaptation(element : Element) -> AdaptationSet raise MpdError {
  let set = AdaptationSet::new()
  set.content_type = optional(element, "contentType")
  set.mime_type = optional(element, "mimeType")
  set.lang = optional(element, "lang")
  set.id = integer(element, "id")
  set.codecs = optional(element, "codecs")
  set.segment_alignment = bool_attr(element, "segmentAlignment")
  set.start_with_sap = integer(element, "startWithSAP")
  set.width = integer(element, "width")
  set.height = integer(element, "height")
  set.frame_rate = rate(element, "frameRate")
  set.audio_sampling_rate = integer(element, "audioSamplingRate")
  set.base_url = text_of_child(element, "BaseURL")
  set.protection = read_protection(element)
  set.template = read_template(element)
  set.segment_list = read_segment_list(element)
  set.segment_base = read_segment_base(element, "SegmentBase")
  set.content_type = content_type(element, set.content_type)
  for representation in element.children_of("Representation") {
    set.representations.push(read_representation(representation))
  }
  set
}

///|
fn content_type(element : Element, written : String?) -> String? {
  match written {
    Some(value) => Some(value)
    None => {
      for component in element.children_of("ContentComponent") {
        match optional(component, "contentType") {
          Some(value) => return Some(value)
          None => ()
        }
      }
      None
    }
  }
}

///|
fn read_representation(element : Element) -> Representation raise MpdError {
  let rep = Representation::new(element.text_of("id"))
  rep.bandwidth = integer(element, "bandwidth")
  rep.codecs = optional(element, "codecs")
  rep.mime_type = optional(element, "mimeType")
  rep.width = integer(element, "width")
  rep.height = integer(element, "height")
  rep.frame_rate = rate(element, "frameRate")
  rep.audio_sampling_rate = integer(element, "audioSamplingRate")
  rep.base_url = text_of_child(element, "BaseURL")
  rep.protection = read_protection(element)
  rep.template = read_template(element)
  rep.segment_list = read_segment_list(element)
  rep.segment_base = read_segment_base(element, "SegmentBase")
  rep
}

///|
fn read_template(element : Element) -> Template? raise MpdError {
  let node = match element.child("SegmentTemplate") {
    Some(node) => node
    None => return None
  }
  let template = Template::new()
  template.timescale = integer64(node, "timescale")
  template.duration = integer64(node, "duration")
  template.start_number = integer64(node, "startNumber")
  template.presentation_time_offset = integer64(node, "presentationTimeOffset")
  template.availability_time_offset = double_attr(
    node, "availabilityTimeOffset",
  )
  template.availability_time_complete = bool_attr(
    node, "availabilityTimeComplete",
  )
  template.initialization = optional(node, "initialization")
  template.media = optional(node, "media")
  match node.child("SegmentTimeline") {
    Some(timeline) =>
      for entry in timeline.children_of("S") {
        template.timeline.push({
          time: integer64(entry, "t"),
          duration: integer64(entry, "d").unwrap_or(0L),
          repeat: integer(entry, "r").unwrap_or(0),
        })
      }
    None => ()
  }
  Some(template)
}
