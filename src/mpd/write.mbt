///|
fn profiles_for(manifest : Manifest) -> String {
  let mut fragments = false
  for period in manifest.periods {
    if period.template != None {
      fragments = true
    }
    for set in period.adaptations {
      if set.template != None {
        fragments = true
      }
      for rep in set.representations {
        if rep.template != None {
          fragments = true
        }
      }
    }
  }
  if fragments {
    "urn:mpeg:dash:profile:isoff-live:2011"
  } else {
    "urn:mpeg:dash:profile:isoff-on-demand:2011"
  }
}

///|
/// Write the manifest as formatted XML.
pub fn Manifest::encode(self : Manifest) -> String {
  let root = element("MPD", [
    ("xmlns", "urn:mpeg:dash:schema:mpd:2011"),
    ("type", self.kind.code()),
    ("profiles", self.profiles.unwrap_or(profiles_for(self))),
    ("minBufferTime", format_duration(self.min_buffer_time.unwrap_or(2.0))),
  ])
  push_attribute(
    root,
    "mediaPresentationDuration",
    self.duration.map(format_duration),
  )
  push_attribute(
    root,
    "minimumUpdatePeriod",
    self.minimum_update_period.map(format_duration),
  )
  push_attribute(root, "availabilityStartTime", self.availability_start)
  push_attribute(root, "publishTime", self.publish_time)
  push_attribute(
    root,
    "timeShiftBufferDepth",
    self.time_shift_buffer_depth.map(format_duration),
  )
  push_attribute(
    root,
    "suggestedPresentationDelay",
    self.suggested_delay.map(format_duration),
  )
  for sd in self.service_descriptions {
    let node = element("ServiceDescription", [])
    push_attribute(node, "id", sd.id.map(fn(v) { v.to_string() }))
    match sd.latency {
      Some(lat) => {
        let lnode = element("Latency", [])
        push_attribute(
          lnode,
          "target",
          lat.target_ms.map(fn(v) { v.to_string() }),
        )
        push_attribute(lnode, "min", lat.min_ms.map(fn(v) { v.to_string() }))
        push_attribute(lnode, "max", lat.max_ms.map(fn(v) { v.to_string() }))
        push_attribute(
          lnode,
          "referenceId",
          lat.reference_id.map(fn(v) { v.to_string() }),
        )
        node.children.push(lnode)
      }
      None => ()
    }
    root.children.push(node)
  }
  match self.base_url {
    Some(value) => root.children.push(text_element("BaseURL", value))
    None => ()
  }
  for ut in self.utc_timings {
    let node = element("UTCTiming", [("schemeIdUri", ut.scheme_id_uri)])
    push_attribute(node, "value", ut.value)
    root.children.push(node)
  }
  for period in self.periods {
    root.children.push(period.encode())
  }
  render(root)
}

///|
fn Period::encode(self : Period) -> Element {
  let out = element("Period", [])
  push_attribute(out, "id", self.id)
  push_attribute(out, "start", self.start.map(format_duration))
  push_attribute(out, "duration", self.duration.map(format_duration))
  for protection in self.protection {
    out.children.push(content_protection_element(protection))
  }
  for es in self.event_streams {
    let node = element("EventStream", [("schemeIdUri", es.scheme_id_uri)])
    push_attribute(node, "value", es.value)
    push_attribute(node, "timescale", es.timescale.map(fn(v) { v.to_string() }))
    for ev in es.events {
      let enode = element("Event", [])
      push_attribute(
        enode,
        "presentationTime",
        ev.presentation_time.map(fn(v) { v.to_string() }),
      )
      push_attribute(
        enode,
        "duration",
        ev.duration.map(fn(v) { v.to_string() }),
      )
      push_attribute(enode, "id", ev.id)
      push_attribute(enode, "messageData", ev.message_data)
      node.children.push(enode)
    }
    out.children.push(node)
  }
  match self.base_url {
    Some(value) => out.children.push(text_element("BaseURL", value))
    None => ()
  }
  match self.segment_base {
    Some(value) => out.children.push(segment_base_element(value))
    None => ()
  }
  match self.segment_list {
    Some(value) => out.children.push(segment_list_element(value))
    None => ()
  }
  match self.template {
    Some(value) => out.children.push(template_element(value))
    None => ()
  }
  for adaptation in self.adaptations {
    out.children.push(adaptation.encode())
  }
  out
}

///|
fn AdaptationSet::encode(self : AdaptationSet) -> Element {
  let out = element("AdaptationSet", [])
  push_attribute(out, "id", self.id.map(fn(v) { v.to_string() }))
  push_attribute(out, "contentType", self.content_type)
  push_attribute(out, "mimeType", self.mime_type)
  push_attribute(out, "lang", self.lang)
  push_attribute(out, "codecs", self.codecs)
  push_attribute(
    out,
    "segmentAlignment",
    self.segment_alignment.map(fn(v) { if v { "true" } else { "false" } }),
  )
  push_attribute(
    out,
    "startWithSAP",
    self.start_with_sap.map(fn(v) { v.to_string() }),
  )
  push_attribute(out, "width", self.width.map(fn(v) { v.to_string() }))
  push_attribute(out, "height", self.height.map(fn(v) { v.to_string() }))
  push_attribute(out, "frameRate", self.frame_rate.map(shortest))
  push_attribute(
    out,
    "audioSamplingRate",
    self.audio_sampling_rate.map(fn(v) { v.to_string() }),
  )
  for protection in self.protection {
    out.children.push(content_protection_element(protection))
  }
  match self.base_url {
    Some(value) => out.children.push(text_element("BaseURL", value))
    None => ()
  }
  match self.segment_base {
    Some(value) => out.children.push(segment_base_element(value))
    None => ()
  }
  match self.segment_list {
    Some(value) => out.children.push(segment_list_element(value))
    None => ()
  }
  match self.template {
    Some(value) => out.children.push(template_element(value))
    None => ()
  }
  for rep in self.representations {
    out.children.push(rep.encode())
  }
  out
}

///|
fn Representation::encode(self : Representation) -> Element {
  let out = element("Representation", [("id", self.id)])
  push_attribute(out, "bandwidth", self.bandwidth.map(fn(v) { v.to_string() }))
  push_attribute(out, "mimeType", self.mime_type)
  push_attribute(out, "codecs", self.codecs)
  push_attribute(out, "width", self.width.map(fn(v) { v.to_string() }))
  push_attribute(out, "height", self.height.map(fn(v) { v.to_string() }))
  push_attribute(out, "frameRate", self.frame_rate.map(shortest))
  push_attribute(
    out,
    "audioSamplingRate",
    self.audio_sampling_rate.map(fn(v) { v.to_string() }),
  )
  for protection in self.protection {
    out.children.push(content_protection_element(protection))
  }
  match self.base_url {
    Some(value) => out.children.push(text_element("BaseURL", value))
    None => ()
  }
  match self.segment_base {
    Some(value) => out.children.push(segment_base_element(value))
    None => ()
  }
  match self.segment_list {
    Some(value) => out.children.push(segment_list_element(value))
    None => ()
  }
  match self.template {
    Some(value) => out.children.push(template_element(value))
    None => ()
  }
  out
}

///|
fn push_attribute(
  element : Element,
  name : StringView,
  value : String?,
) -> Unit {
  match value {
    Some(text) => element.attributes.push((name.to_owned(), text))
    None => ()
  }
}

///|
fn template_element(template : Template) -> Element {
  let out = element("SegmentTemplate", [])
  push_attribute(
    out,
    "timescale",
    template.timescale.map(fn(v) { v.to_string() }),
  )
  push_attribute(
    out,
    "duration",
    template.duration.map(fn(v) { v.to_string() }),
  )
  push_attribute(
    out,
    "startNumber",
    template.start_number.map(fn(v) { v.to_string() }),
  )
  push_attribute(
    out,
    "presentationTimeOffset",
    template.presentation_time_offset.map(fn(v) { v.to_string() }),
  )
  push_attribute(
    out,
    "availabilityTimeOffset",
    template.availability_time_offset.map(shortest),
  )
  push_attribute(
    out,
    "availabilityTimeComplete",
    template.availability_time_complete.map(fn(v) {
      if v {
        "true"
      } else {
        "false"
      }
    }),
  )
  push_attribute(out, "initialization", template.initialization)
  push_attribute(out, "media", template.media)
  if template.timeline.length() > 0 {
    let timeline = element("SegmentTimeline", [])
    for entry in template.timeline {
      let node = element("S", [])
      push_attribute(node, "t", entry.time.map(fn(v) { v.to_string() }))
      node.attributes.push(("d", entry.duration.to_string()))
      if entry.repeat != 0 {
        node.attributes.push(("r", entry.repeat.to_string()))
      }
      timeline.children.push(node)
    }
    out.children.push(timeline)
  }
  out
}
