///|
test "webvtt parse encode and vttc" {
  let src =
    #|WEBVTT
    #|
    #|00:00:01.000 --> 00:00:03.500 align:start
    #|Hello world
    #|
    #|cue-2
    #|00:04.250 --> 00:06.000
    #|Second line
    #|
  let vtt = @text.WebVtt::parse(src[:])
  assert_eq(vtt.cues.length(), 2)
  assert_eq(vtt.cues[0].start_ms, 1000L)
  assert_eq(vtt.cues[0].end_ms, 3500L)
  assert_eq(vtt.cues[0].settings, "align:start")
  assert_eq(vtt.cues[1].id, Some("cue-2"))
  assert_eq(vtt.cues[1].start_ms, 4250L)
  let enc = vtt.encode()
  let re = @text.WebVtt::parse(enc[:])
  assert_eq(re, vtt)
  let vttc = @text.encode_wvtt_sample(vtt.cues)
  assert_true(vttc.length() > 20)
}

///|
test "ttml parse encode via moonxml" {
  let xml_doc =
    #|<?xml version="1.0" encoding="utf-8"?>
    #|<tt xmlns="http://www.w3.org/ns/ttml" xml:lang="en">
    #|  <body>
    #|    <div>
    #|      <p xml:id="c1" begin="00:00:01.000" end="00:00:02.500">Hi TTML</p>
    #|      <p begin="3.0s" end="4.5s">Bye</p>
    #|    </div>
    #|  </body>
    #|</tt>
  let ttml = @text.Ttml::parse(xml_doc[:])
  assert_eq(ttml.lang, Some("en"))
  assert_eq(ttml.cues.length(), 2)
  assert_eq(ttml.cues[0].text, "Hi TTML")
  assert_eq(ttml.cues[1].start_ms, 3000L)
  let out = ttml.encode()
  let again = @text.Ttml::parse(out[:])
  assert_eq(again.cues.length(), 2)
  assert_eq(again.cues[0].text, "Hi TTML")
  assert_true(@text.encode_stpp_sample(ttml).length() > 0)
}
