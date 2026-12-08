extends AudioStreamPlayer
## Small original cues, synthesized once on startup; no downloaded audio/assets.

const RATE := 22050
var muted := false
var cues: Dictionary = {}

func _ready() -> void:
	volume_db = -18.0
	cues["click"] = _tone([570.0, 790.0], 0.085)
	cues["depart"] = _tone([523.25, 659.25, 783.99], 0.115)
	cues["train"] = _tone([330.0, 440.0], 0.16)
	cues["clear"] = _tone([440.0, 554.37, 659.25, 880.0], 0.15)

func cue(name: String) -> void:
	if muted or DisplayServer.get_name() == "headless" or not cues.has(name):
		return
	stream = cues[name]
	play()

func _tone(notes: Array, seconds_per_note: float) -> AudioStreamWAV:
	var samples := roundi(RATE * seconds_per_note)
	var values := PackedByteArray()
	values.resize(samples * notes.size() * 2)
	for note in range(notes.size()):
		var frequency := float(notes[note])
		for i in range(samples):
			var progress := float(i) / samples
			var edge := minf(1.0, minf(progress * 24.0, (1.0 - progress) * 6.0))
			var energy := sin(TAU * i * frequency / RATE) + sin(TAU * i * frequency * 2.0 / RATE) * 0.10
			values.encode_s16((note * samples + i) * 2, roundi(energy * edge * 5600))
	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.mix_rate = RATE
	out.data = values
	return out
