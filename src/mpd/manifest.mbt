///|
/// Whether a presentation is a file to play or a stream still being written.
#derive(Eq, @debug.Debug)
pub(all) enum Kind {
  Static
  Dynamic
  Other(String)
}

///|
pub fn Kind::code(self : Kind) -> String {
  match self {
    Static => "static"
    Dynamic => "dynamic"
    Other(name) => name
  }
}

///|
pub fn Kind::of(code : StringView) -> Kind {
  if code == "static" {
    Static
  } else if code == "dynamic" {
    Dynamic
  } else {
    Other(code.to_owned())
  }
}

///|
/// How the segments of a representation are addressed.
#derive(Eq, @debug.Debug)
pub(all) struct Template {
  mut timescale : Int64?
  mut duration : Int64?
  mut start_number : Int64?
  mut presentation_time_offset : Int64?
  mut availability_time_offset : Double?
  mut availability_time_complete : Bool?
  mut initialization : String?
  mut media : String?
  mut timeline : Array[Timeline]
}

///|
pub fn Template::new() -> Template {
  {
    timescale: None,
    duration: None,
    start_number: None,
    presentation_time_offset: None,
    availability_time_offset: None,
    availability_time_complete: None,
    initialization: None,
    media: None,
    timeline: [],
  }
}

///|
/// Segment timeline entry (`<S t="..." d="..." r="..."/>`).
#derive(Eq, @debug.Debug)
pub(all) struct Timeline {
  mut time : Int64?
  mut duration : Int64
  mut repeat : Int32
}

///|
pub fn Timeline::new(
  duration : Int64,
  repeat~ : Int32 = 0,
  time? : Int64,
) -> Timeline {
  { time, duration, repeat, }
}

///|
pub fn Timeline::span(self : Timeline) -> Int64 {
  if self.repeat < 0 {
    self.duration
  } else {
    self.duration * (self.repeat.to_int64() + 1L)
  }
}

///|
/// LL-DASH `<Latency>` element inside `<ServiceDescription>`.
#derive(Eq, @debug.Debug)
pub(all) struct Latency {
  mut target_ms : Int64?
  mut min_ms : Int64?
  mut max_ms : Int64?
  mut reference_id : Int32?
}

///|
pub fn Latency::new(
  target_ms? : Int64,
  min_ms? : Int64,
  max_ms? : Int64,
  reference_id? : Int32,
) -> Latency {
  { target_ms, min_ms, max_ms, reference_id, }
}

///|
/// LL-DASH `<ServiceDescription>` element.
#derive(Eq, @debug.Debug)
pub(all) struct ServiceDescription {
  mut id : Int32?
  mut latency : Latency?
}

///|
pub fn ServiceDescription::new(
  id? : Int32,
  latency? : Latency,
) -> ServiceDescription {
  { id, latency, }
}

///|
/// `<UTCTiming>` clock synchronization element.
#derive(Eq, @debug.Debug)
pub(all) struct UtcTiming {
  mut scheme_id_uri : String
  mut value : String?
}

///|
pub fn UtcTiming::new(scheme_id_uri : String, value? : String) -> UtcTiming {
  { scheme_id_uri, value, }
}

///|
/// `<Event>` entry inside an `<EventStream>`.
#derive(Eq, @debug.Debug)
pub(all) struct Event {
  mut presentation_time : Int64?
  mut duration : Int64?
  mut id : String?
  mut message_data : String?
}

///|
/// `<EventStream>` element for SCTE-35 / timed metadata events.
#derive(Eq, @debug.Debug)
pub(all) struct EventStream {
  mut scheme_id_uri : String
  mut value : String?
  mut timescale : Int64?
  mut events : Array[Event]
}

///|
pub fn EventStream::new(
  scheme_id_uri : String,
  value? : String,
  timescale? : Int64,
) -> EventStream {
  { scheme_id_uri, value, timescale, events: [], }
}

///|
/// One encoding of the presentation.
#derive(Eq, @debug.Debug)
pub(all) struct Representation {
  mut id : String
  mut bandwidth : Int32?
  mut codecs : String?
  mut mime_type : String?
  mut width : Int32?
  mut height : Int32?
  mut frame_rate : Double?
  mut audio_sampling_rate : Int32?
  mut base_url : String?
  mut template : Template?
  mut segment_list : SegmentList?
  mut segment_base : SegmentBase?
  mut protection : Array[ContentProtection]
}

///|
pub fn Representation::new(id : String, bandwidth? : Int32) -> Representation {
  {
    id,
    bandwidth,
    codecs: None,
    mime_type: None,
    width: None,
    height: None,
    frame_rate: None,
    audio_sampling_rate: None,
    base_url: None,
    template: None,
    segment_list: None,
    segment_base: None,
    protection: [],
  }
}

///|
/// A group of representations a player chooses between.
#derive(Eq, @debug.Debug)
pub(all) struct AdaptationSet {
  mut id : Int32?
  mut content_type : String?
  mut mime_type : String?
  mut lang : String?
  mut codecs : String?
  mut segment_alignment : Bool?
  mut start_with_sap : Int32?
  mut width : Int32?
  mut height : Int32?
  mut frame_rate : Double?
  mut audio_sampling_rate : Int32?
  mut base_url : String?
  mut template : Template?
  mut segment_list : SegmentList?
  mut segment_base : SegmentBase?
  mut protection : Array[ContentProtection]
  mut representations : Array[Representation]
}

///|
pub fn AdaptationSet::new(
  content_type? : String,
  mime_type? : String,
  lang? : String,
) -> AdaptationSet {
  {
    id: None,
    content_type,
    mime_type,
    lang,
    codecs: None,
    segment_alignment: None,
    start_with_sap: None,
    width: None,
    height: None,
    frame_rate: None,
    audio_sampling_rate: None,
    base_url: None,
    template: None,
    segment_list: None,
    segment_base: None,
    protection: [],
    representations: [],
  }
}

///|
/// A stretch of the presentation played on its own.
#derive(Eq, @debug.Debug)
pub(all) struct Period {
  mut id : String?
  mut start : Double?
  mut duration : Double?
  mut base_url : String?
  mut template : Template?
  mut segment_list : SegmentList?
  mut segment_base : SegmentBase?
  mut protection : Array[ContentProtection]
  mut event_streams : Array[EventStream]
  mut adaptations : Array[AdaptationSet]
}

///|
pub fn Period::new(id? : String, start? : Double) -> Period {
  {
    id,
    start,
    duration: None,
    base_url: None,
    template: None,
    segment_list: None,
    segment_base: None,
    protection: [],
    event_streams: [],
    adaptations: [],
  }
}

///|
/// A media presentation description (DASH / LL-DASH).
#derive(Eq, @debug.Debug)
pub(all) struct Manifest {
  mut kind : Kind
  mut profiles : String?
  mut min_buffer_time : Double?
  mut duration : Double?
  mut minimum_update_period : Double?
  mut availability_start : String?
  mut publish_time : String?
  mut time_shift_buffer_depth : Double?
  mut suggested_delay : Double?
  mut base_url : String?
  mut service_descriptions : Array[ServiceDescription]
  mut utc_timings : Array[UtcTiming]
  mut periods : Array[Period]
}

///|
pub fn Manifest::new(kind~ : Kind = Static) -> Manifest {
  {
    kind,
    profiles: None,
    min_buffer_time: None,
    duration: None,
    minimum_update_period: None,
    availability_start: None,
    publish_time: None,
    time_shift_buffer_depth: None,
    suggested_delay: None,
    base_url: None,
    service_descriptions: [],
    utc_timings: [],
    periods: [],
  }
}
