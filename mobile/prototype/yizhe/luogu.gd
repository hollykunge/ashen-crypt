extends Node
## 锣鼓班子：现场合成几样戏曲打击乐，按拍子精确排进音频流，同时给画面一个跟声音对齐的时钟。
##
## 锣鼓经里的字就是音色名：
##   仓 = 大锣 + 铙钹 + 小锣一齐打（最重的一下）
##   才 = 铙钹敞开打       七 = 铙钹捂着打（短）
##   台 = 小锣（音往上挑） 大 = 单皮鼓（板鼓，脆）
##   冬 = 堂鼓（闷）
## 另有几声效果：格挡的「锵」、挨打的闷响、台下叫好的哄声、灯灭的沉锣。
##
## 背景锣鼓用 AudioStreamGenerator 一个样本一个样本地排，落点精确到样本；
## 玩家自己点出来的那几下（出招的「仓」、格挡的「锵」）要立刻响，走另一路低延迟的复音播放器。

const SOUNDS := ["cang", "cai", "qi", "tai", "da", "dong", "clang", "thud", "cheer", "dim", "boom"]
const BUFFER := 0.1

var rate := 44100.0
var samples := {}  # 名字 -> PackedFloat32Array

var _gen := AudioStreamGenerator.new()
var _player := AudioStreamPlayer.new()
var _pb: AudioStreamGeneratorPlayback
var _capacity := 0
var _written := 0  # 已经推进音频流的样本数
var _voices: Array = []  # [起始样本, 样本数组, 音量]
var _now_player := AudioStreamPlayer.new()
var _now_pb: AudioStreamPlaybackPolyphonic
var _wavs := {}

var _clock := 0.0  # 画面用的时钟（秒）：平滑地跟着「正在听到的那一刻」
var _started := false
var audio_clock := true  # 录帧时关掉，时钟只按帧走
var muted := false
var sound_log: Array = []  # 录帧时把每一声记下来 [时刻, 音色, 音量]，最后混成 wav 配进视频
var recording := false


func _ready() -> void:
	rate = AudioServer.get_mix_rate()
	var t0 := Time.get_ticks_msec()
	_build_all()
	print("锣鼓合成 %d ms，采样率 %d" % [Time.get_ticks_msec() - t0, rate])
	_gen.mix_rate = rate
	_gen.buffer_length = BUFFER
	_player.stream = _gen
	add_child(_player)
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = 16
	_now_player.stream = poly
	add_child(_now_player)
	for name in samples:
		_wavs[name] = _to_wav(samples[name])


func start() -> void:
	_player.play()
	_pb = _player.get_stream_playback()
	_capacity = _pb.get_frames_available()
	_now_player.play()
	_now_pb = _now_player.get_stream_playback()
	_started = true
	_written = 0
	_clock = -0.02


## 画面时钟：这一刻耳朵听到的是第几秒
func time() -> float:
	return _clock


## 已经推进音频流的时刻：排拍子要排在它后面
func written_time() -> float:
	# 录帧时游戏比真实时间跑得快，音频流跟不上，排程只看画面时钟
	if not audio_clock:
		return _clock + BUFFER
	return _written / rate


func advance(delta: float) -> void:
	if not _started:
		return
	_clock += delta
	if audio_clock:
		var buffered := _capacity - _pb.get_frames_available()
		var heard := (_written - buffered) / rate - AudioServer.get_output_latency()
		var err := heard - _clock
		# 混音是一块一块推的，听到的时刻会跳；画面时钟按帧走，只慢慢往它身上靠
		if absf(err) > 0.08:
			_clock = heard
		else:
			_clock += err * 0.08
	_fill()


## 在 t 秒（歌里的时刻）响一声
func at(t: float, name: String, gain := 1.0) -> void:
	if recording:
		sound_log.append([t, name, gain])
	if muted or not samples.has(name):
		return
	var frame := int(round(t * rate))
	if frame < _written:
		return
	_voices.append([frame, samples[name], gain])


## t 秒以后还没推进去的声音全部撤掉（精怪提前倒下，后面排好的锣鼓要改）
func cancel_after(t: float) -> void:
	if recording:
		sound_log = sound_log.filter(func(e: Array) -> bool: return e[0] < t)
	var frame := int(round(t * rate))
	_voices = _voices.filter(func(v: Array) -> bool: return v[0] < frame)


## 立刻响（玩家点出来的声音）
func now(name: String, gain := 1.0) -> void:
	if recording:
		sound_log.append([_clock, name, gain])
	if muted or _now_pb == null or not _wavs.has(name):
		return
	_now_pb.play_stream(_wavs[name], 0.0, linear_to_db(gain))


func _fill() -> void:
	var avail := _pb.get_frames_available()
	if avail <= 0:
		return
	var mix := PackedFloat32Array()
	mix.resize(avail)
	var start := _written
	var stop := _written + avail
	var keep: Array = []
	for v in _voices:
		var at_frame: int = v[0]
		var data: PackedFloat32Array = v[1]
		var gain: float = v[2]
		var end := at_frame + data.size()
		if at_frame >= stop:
			keep.append(v)
			continue
		var a := maxi(start, at_frame)
		var b := mini(stop, end)
		for f in range(a, b):
			mix[f - start] += data[f - at_frame] * gain
		if end > stop:
			keep.append(v)
	_voices = keep
	var out := PackedVector2Array()
	out.resize(avail)
	for i in avail:
		var s := mix[i]
		s = s / (1.0 + absf(s) * 0.6)  # 软削顶，几样一齐打也不炸
		out[i] = Vector2(s, s)
	_pb.push_buffer(out)
	_written = stop


# ---------------------------------------------------------------- 合成

func _build_all() -> void:
	seed(7)
	var daluo := _gong(240.0, 0.78, 1.7, [1.0, 1.47, 2.09, 2.74, 3.41], [1.0, 0.55, 0.42, 0.26, 0.16], 0.55)
	var xiaoluo := _gong(820.0, 1.16, 0.65, [1.0, 2.31, 3.17], [1.0, 0.35, 0.18], 0.22)
	var nao_open := _cymbal(0.36, 0.9)
	var nao_shut := _cymbal(0.07, 0.8)
	var bangu := _ping(1750.0, 0.025, 0.9)
	var tanggu := _drum(118.0, 68.0, 0.2)
	samples.cang = _mix([[daluo, 0.85], [nao_open, 0.42], [xiaoluo, 0.18]])
	samples.cai = _mix([[nao_open, 0.7], [xiaoluo, 0.12]])
	samples.qi = _mix([[nao_shut, 0.6]])
	samples.tai = _mix([[xiaoluo, 0.55]])
	samples.da = _mix([[bangu, 0.55]])
	samples.dong = _mix([[tanggu, 0.8]])
	samples.clang = _mix([[nao_open, 0.85], [_ping(2900.0, 0.08, 0.7), 0.5], [bangu, 0.5]])
	samples.thud = _mix([[_drum(90.0, 45.0, 0.28), 1.0], [_noise_burst(0.12, 0.25), 0.5]])
	samples.cheer = _crowd(1.1)
	samples.dim = _gong(150.0, 0.85, 2.6, [1.0, 1.52, 2.2], [1.0, 0.4, 0.2], 1.0)
	samples.boom = _mix([[_gong(180.0, 0.8, 2.2, [1.0, 1.47, 2.09, 2.74], [1.0, 0.6, 0.4, 0.25], 0.7), 0.95],
		[nao_open, 0.5], [tanggu, 0.6]])
	# 合成用固定种子（每次音色一样），合成完把全局随机数放开，不然妖的出招和掉落每局都一样
	randomize()


func _mix(parts: Array) -> PackedFloat32Array:
	var n := 0
	for p in parts:
		n = maxi(n, p[0].size())
	var out := PackedFloat32Array()
	out.resize(n)
	for p in parts:
		var d: PackedFloat32Array = p[0]
		var g: float = p[1]
		for i in d.size():
			out[i] += d[i] * g
	return out


## 锣：几道不成倍数的泛音，音高在头几百毫秒里滑（大锣往下、小锣往上），高泛音衰得快，起头一小撮噪声
func _gong(f0: float, glide: float, length: float, ratios: Array, amps: Array, tau: float) -> PackedFloat32Array:
	var n := int(length * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in ratios.size():
		var phase := randf() * TAU
		var detune := 1.0 + (randf() - 0.5) * 0.004
		var decay := tau / (1.0 + k * 0.55)
		for i in n:
			var t := i / rate
			var bend := lerpf(1.0, glide, 1.0 - exp(-t / 0.18))
			phase += TAU * f0 * ratios[k] * detune * bend / rate
			out[i] += sin(phase) * amps[k] * exp(-t / decay)
	var attack := int(0.012 * rate)
	for i in mini(attack * 3, n):
		var e := exp(-float(i) / attack)
		out[i] += (randf() * 2.0 - 1.0) * 0.6 * e
	for i in mini(int(0.004 * rate), n):
		out[i] *= float(i) / (0.004 * rate)
	return _normalize(out, 0.9)


## 钹：一把高频不和谐的正弦加白噪声，高通一下，指数衰减
func _cymbal(tau: float, peak: float) -> PackedFloat32Array:
	var n := int((tau * 5.0 + 0.02) * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var freqs: Array = []
	for k in 14:
		freqs.append([randf_range(1700.0, 7200.0), randf() * TAU])
	var last := 0.0
	var hp := 0.0
	var lp := 0.0
	for i in n:
		var t := i / rate
		var s := (randf() * 2.0 - 1.0) * 0.5
		for f in freqs:
			s += sin(f[1] + TAU * f[0] * t) * 0.15
		hp = 0.86 * (hp + s - last)
		last = s
		lp += (hp - lp) * 0.55  # 削掉最尖的嘶声，留下钹的「镲」
		out[i] = lp * exp(-t / tau)
	return _normalize(out, peak)


## 板鼓：短促的木头「嗒」
func _ping(f: float, tau: float, peak: float) -> PackedFloat32Array:
	var n := int(tau * 7.0 * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / rate
		var click := (randf() * 2.0 - 1.0) * exp(-t / 0.0025)
		out[i] = sin(TAU * f * t) * exp(-t / tau) + click * 0.5
	return _normalize(out, peak)


## 堂鼓：低音往下坠
func _drum(f_hi: float, f_lo: float, tau: float) -> PackedFloat32Array:
	var n := int(tau * 5.0 * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := i / rate
		var f := f_lo + (f_hi - f_lo) * exp(-t / 0.05)
		phase += TAU * f / rate
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.08
		out[i] = (sin(phase) + lp * 0.9 * exp(-t / 0.02)) * exp(-t / tau)
	return _normalize(out, 0.95)


func _noise_burst(length: float, tau: float) -> PackedFloat32Array:
	var n := int(length * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.15
		out[i] = lp * exp(-(i / rate) / tau)
	return _normalize(out, 0.8)


## 台下叫好：一群人「好——」，带通噪声加几道浮动的人声共振峰，起得快、拖一下尾
func _crowd(length: float) -> PackedFloat32Array:
	var n := int(length * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var voices: Array = []
	for k in 9:
		voices.append([randf_range(160.0, 320.0), randf() * TAU, randf_range(0.0, 0.12), randf_range(4.0, 7.0)])
	var bp1 := 0.0
	var bp2 := 0.0
	for i in n:
		var t := i / rate
		var s := 0.0
		for v in voices:
			if t < v[2]:
				continue
			var vt: float = t - v[2]
			var vib: float = 1.0 + 0.03 * sin(TAU * v[3] * vt)
			var f: float = v[0] * vib * (1.0 - 0.12 * clampf(vt / length, 0.0, 1.0))
			v[1] += TAU * f / rate
			# 粗糙的声门脉冲：几次谐波，元音「ao」靠 700Hz 上下的谐波撑着
			var p: float = v[1]
			s += (sin(p) * 0.5 + sin(p * 2.0) * 0.6 + sin(p * 3.0) * 0.7 + sin(p * 4.0) * 0.4 + sin(p * 5.0) * 0.2) \
				* minf(vt / 0.05, 1.0) * 0.14
		bp1 += ((randf() * 2.0 - 1.0) - bp1) * 0.12
		bp2 += (bp1 - bp2) * 0.12
		s += (bp1 - bp2) * 1.4
		var env := minf(t / 0.06, 1.0) * exp(-maxf(t - 0.25, 0.0) / 0.3)
		out[i] = s * env
	return _normalize(out, 0.7)


func _normalize(d: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0001
	for v in d:
		m = maxf(m, absf(v))
	var k := peak / m
	for i in d.size():
		d[i] *= k
	return d


func _to_wav(d: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(d.size() * 2)
	for i in d.size():
		bytes.encode_s16(i * 2, int(clampf(d[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(rate)
	w.stereo = false
	w.data = bytes
	return w


## 调试：把一串 [时刻, 音色] 混成 wav 存盘，拿去听或者看波形
func render_to_file(events: Array, length: float, path: String) -> void:
	var n := int(length * rate)
	var mix := PackedFloat32Array()
	mix.resize(n)
	for e in events:
		var d: PackedFloat32Array = samples[e[1]]
		var at_frame := int(e[0] * rate)
		if at_frame < 0 or at_frame >= n:
			continue
		var g: float = e[2] if e.size() > 2 else 1.0
		for i in mini(d.size(), n - at_frame):
			mix[at_frame + i] += d[i] * g
	for i in n:
		mix[i] = mix[i] / (1.0 + absf(mix[i]) * 0.6)
	_to_wav(mix).save_to_wav(path)
