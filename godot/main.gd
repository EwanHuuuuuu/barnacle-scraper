extends Node2D
## 刮藤壶原型：手指（或鼠标）划过藤壶把它刮下来。
## 所有画面和音效都是代码生成的，不需要任何素材文件。

# ---------------- 可以调的手感参数 ----------------
const TOOL_RADIUS := 34.0        # 刮刀的判定半径
const HP_PER_RADIUS := 9.0       # 藤壶越大越难刮：需要划过的像素 = 半径 × 这个数
const MAX_DAMAGE_PER_MOVE := 90.0
const GRAVITY := 2600.0
const COMBO_WINDOW := 0.7        # 连续刮掉的间隔小于这个秒数就算连击
const HITSTOP_BASE := 0.035      # 顿帧时长（秒）
const HAPTIC_MS := 15            # 震动时长（毫秒）

# ---------------- 数据结构 ----------------
class Barnacle:
	var off: Vector2              # 相对礁石中心的位置
	var r: float
	var hp: float
	var hp_max: float
	var rot: float
	var plates: int
	var tint: float
	var wob := Vector2.ZERO       # 被刮时的晃动
	var wob_v := Vector2.ZERO

class Debris:
	var pos: Vector2
	var vel: Vector2
	var rot: float
	var av: float
	var r: float
	var plates: int
	var tint: float

class Bit:
	var pos: Vector2
	var vel: Vector2
	var life: float
	var life_max: float
	var size: float
	var color: Color

class FloatText:
	var pos: Vector2
	var text: String
	var life: float
	var size: int
	var color: Color

# ---------------- 状态 ----------------
var rng := RandomNumberGenerator.new()
var screen := Vector2(720, 1280)
var rock_center := Vector2.ZERO
var rock_poly := PackedVector2Array()
var rock_spots: Array[Vector3] = []   # x, y = 位置, z = 半径
var scars: Array[Vector3] = []        # 藤壶脱落后留下的白色印子
var barnacles: Array[Barnacle] = []
var debris: Array[Debris] = []
var bits: Array[Bit] = []
var popups: Array[FloatText] = []

var touching := false
var touch_pos := Vector2.ZERO
var last_pos := Vector2.ZERO
var removed_total := 0
var level := 1
var combo := 0
var combo_timer := 0.0
var shake := 0.0
var scratch_cooldown := 0.0
var show_hint := true

var cam: Camera2D
var score_label: Label
var font: Font
var players: Array[AudioStreamPlayer] = []
var next_player := 0
var pop_sound: AudioStreamWAV
var scratch_sound: AudioStreamWAV


func _ready() -> void:
	rng.randomize()
	font = ThemeDB.fallback_font

	cam = Camera2D.new()
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	add_child(cam)
	cam.make_current()

	var ui := CanvasLayer.new()
	add_child(ui)
	score_label = Label.new()
	score_label.position = Vector2(28, 36)
	score_label.add_theme_font_size_override("font_size", 40)
	score_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	ui.add_child(score_label)

	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	pop_sound = make_pop_sound()
	scratch_sound = make_scratch_sound()

	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	new_level()


func _on_resize() -> void:
	screen = get_viewport_rect().size
	rock_center = Vector2(screen.x * 0.5, screen.y * 0.55)


# ---------------- 关卡 ----------------
func new_level() -> void:
	build_rock()
	scars.clear()
	spawn_barnacles(min(14 + level * 6, 70))
	update_label()


func build_rock() -> void:
	rock_poly.clear()
	var n := 56
	var base: float = min(screen.x * 0.44, screen.y * 0.3)
	var phase := rng.randf() * TAU
	for i in n:
		var a := TAU * i / n
		var r := base * (1.0 + 0.08 * sin(3.0 * a + phase) + 0.05 * sin(5.0 * a + phase * 2.0)
				+ rng.randf_range(-0.02, 0.02))
		rock_poly.append(Vector2(cos(a) * r * 1.05, sin(a) * r * 1.3))
	rock_spots.clear()
	var tries := 0
	while rock_spots.size() < 45 and tries < 2000:
		tries += 1
		var p := Vector2(rng.randf_range(-base, base), rng.randf_range(-base * 1.3, base * 1.3))
		if Geometry2D.is_point_in_polygon(p, rock_poly):
			rock_spots.append(Vector3(p.x, p.y, rng.randf_range(4, 16)))


func spawn_barnacles(count: int) -> void:
	barnacles.clear()
	var tries := 0
	while barnacles.size() < count and tries < 5000:
		tries += 1
		var r := rng.randf_range(14, 30)
		if rng.randf() < 0.12:
			r = rng.randf_range(32, 42)  # 偶尔来一个大的
		var p := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * Vector2(screen.x * 0.47, screen.y * 0.4)
		# 整个藤壶都要在礁石上
		var inside := true
		for k in 6:
			var a := TAU * k / 6.0
			if not Geometry2D.is_point_in_polygon(p + Vector2(cos(a), sin(a)) * r, rock_poly):
				inside = false
				break
		if not inside:
			continue
		var overlap := false
		for b in barnacles:
			if p.distance_to(b.off) < (r + b.r) * 0.88:
				overlap = true
				break
		if overlap:
			continue
		var bn := Barnacle.new()
		bn.off = p
		bn.r = r
		bn.hp_max = r * HP_PER_RADIUS
		bn.hp = bn.hp_max
		bn.rot = rng.randf() * TAU
		bn.plates = rng.randi_range(5, 7)
		bn.tint = rng.randf_range(0.8, 1.0)
		barnacles.append(bn)


func level_clear() -> void:
	add_popup(Vector2(screen.x * 0.5, screen.y * 0.3), "REEF CLEAN!", 64, Color(1, 0.95, 0.6))
	await get_tree().create_timer(1.3).timeout
	level += 1
	new_level()


# ---------------- 输入 ----------------
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.index != 0:
			return
		touching = t.pressed
		touch_pos = to_world(t.position)
		last_pos = touch_pos
		if t.pressed:
			show_hint = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index != 0:
			return
		touch_pos = to_world(d.position)
		scrape(last_pos, touch_pos)
		last_pos = touch_pos


func to_world(screen_pos: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * screen_pos


func scrape(a: Vector2, b: Vector2) -> void:
	var seg := b - a
	var length := seg.length()
	if length < 0.5:
		return
	var dir := seg / length
	var hit_any := false
	for bn: Barnacle in barnacles.duplicate():
		var center := rock_center + bn.off
		var closest := Geometry2D.get_closest_point_to_segment(center, a, b)
		if closest.distance_to(center) > bn.r + TOOL_RADIUS:
			continue
		hit_any = true
		var dmg: float = min(length, MAX_DAMAGE_PER_MOVE)
		bn.hp -= dmg
		bn.wob_v += dir * dmg * 9.0
		if rng.randf() < 0.35:
			spawn_bits(center + bn.wob, dir, 1, false)
		if bn.hp <= 0.0:
			pop(bn, dir)
	if hit_any and scratch_cooldown <= 0.0:
		play(scratch_sound, rng.randf_range(0.8, 1.3), -14.0)
		scratch_cooldown = 0.06


# ---------------- 刮掉一个藤壶：所有“爽感”都在这里 ----------------
func pop(bn: Barnacle, dir: Vector2) -> void:
	barnacles.erase(bn)
	var center := rock_center + bn.off + bn.wob

	var d := Debris.new()
	d.pos = center
	d.vel = dir * rng.randf_range(450, 750) + Vector2(0, -rng.randf_range(350, 650))
	d.rot = bn.rot
	d.av = rng.randf_range(-14, 14)
	d.r = bn.r
	d.plates = bn.plates
	d.tint = bn.tint
	debris.append(d)

	scars.append(Vector3(bn.off.x, bn.off.y, bn.r))
	spawn_bits(center, dir, 12, false)  # 碎壳
	spawn_bits(center, dir, 8, true)    # 水花

	combo = combo + 1 if combo_timer > 0.0 else 1
	combo_timer = COMBO_WINDOW
	var pitch: float = 1.0 + min(combo, 12) * 0.06  # 连击越多音调越高
	play(pop_sound, pitch * rng.randf_range(0.95, 1.05), -3.0)

	hitstop(HITSTOP_BASE + min(bn.r, 40.0) / 40.0 * 0.03)
	shake = max(shake, 5.0 + bn.r * 0.25)
	haptic(HAPTIC_MS)

	removed_total += 1
	update_label()
	if combo >= 3:
		add_popup(center, "x%d" % combo, 30 + min(combo, 10) * 3, Color(1, 0.85, 0.3))
	else:
		add_popup(center, "+1", 30, Color(1, 1, 1))

	if barnacles.is_empty():
		level_clear()


func hitstop(duration: float) -> void:
	if Engine.time_scale < 1.0:
		return
	Engine.time_scale = 0.0
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0


func haptic(ms: int) -> void:
	if OS.has_feature("web"):
		# 网页版：安卓用 navigator.vibrate，iPhone 用 Safari 的开关控件触感（见 web/head_include.html）
		JavaScriptBridge.eval("window.reefHaptic && window.reefHaptic(%d)" % ms, true)
	elif OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
	for joy in Input.get_connected_joypads():
		Input.start_joy_vibration(joy, 0.3, 0.8, ms / 1000.0 * 4.0)


func spawn_bits(at: Vector2, dir: Vector2, count: int, water: bool) -> void:
	for i in count:
		var b := Bit.new()
		b.pos = at + Vector2(rng.randf_range(-8, 8), rng.randf_range(-8, 8))
		var spread := dir.rotated(rng.randf_range(-1.2, 1.2))
		b.vel = spread * rng.randf_range(200, 700) + Vector2(0, -rng.randf_range(100, 450))
		b.life_max = rng.randf_range(0.4, 0.9)
		b.life = b.life_max
		if water:
			b.size = rng.randf_range(2, 5)
			b.color = Color(0.7, 0.9, 1.0, 0.8)
		else:
			b.size = rng.randf_range(2.5, 6)
			b.color = Color(0.9, 0.88, 0.8).darkened(rng.randf_range(0, 0.35))
		bits.append(b)


func add_popup(at: Vector2, text: String, size: int, color: Color) -> void:
	var p := FloatText.new()
	p.pos = at
	p.text = text
	p.size = size
	p.color = color
	p.life = 0.9
	popups.append(p)


func update_label() -> void:
	score_label.text = "Removed: %d    Reef %d" % [removed_total, level]


# ---------------- 每帧更新 ----------------
func _process(delta: float) -> void:
	scratch_cooldown -= delta
	combo_timer -= delta

	for bn in barnacles:  # 弹簧晃动，越接近被刮掉晃得越松
		var loose := 1.0 - bn.hp / bn.hp_max
		var k := 900.0 * (1.0 - loose * 0.6)
		bn.wob_v += (-bn.wob * k - bn.wob_v * 16.0) * delta
		bn.wob += bn.wob_v * delta
		bn.wob = bn.wob.limit_length(bn.r * (0.15 + loose * 0.35))

	for d: Debris in debris.duplicate():
		d.vel.y += GRAVITY * delta
		d.pos += d.vel * delta
		d.rot += d.av * delta
		if d.pos.y > screen.y + 200.0:
			debris.erase(d)

	for b: Bit in bits.duplicate():
		b.vel.y += GRAVITY * 0.6 * delta
		b.vel *= 0.985
		b.pos += b.vel * delta
		b.life -= delta
		if b.life <= 0.0:
			bits.erase(b)

	for p: FloatText in popups.duplicate():
		p.pos.y -= 70.0 * delta
		p.life -= delta
		if p.life <= 0.0:
			popups.erase(p)

	if shake > 0.2:
		cam.offset = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * shake
		shake = lerp(shake, 0.0, 1.0 - exp(-delta * 14.0))
	else:
		shake = 0.0
		cam.offset = Vector2.ZERO

	queue_redraw()


# ---------------- 画面 ----------------
func _draw() -> void:
	# 海水背景：上浅下深
	for i in 10:
		var y0 := screen.y * i / 10.0
		var c := Color(0.07, 0.33, 0.39).lerp(Color(0.02, 0.15, 0.2), i / 9.0)
		draw_rect(Rect2(-60, y0 - 2, screen.x + 120, screen.y / 10.0 + 4), c)

	# 礁石
	var poly := PackedVector2Array()
	for v: Vector2 in rock_poly:
		poly.append(rock_center + v)
	draw_colored_polygon(poly, Color(0.42, 0.37, 0.32))
	var hi := PackedVector2Array()
	for v: Vector2 in rock_poly:
		hi.append(rock_center + v * 0.86 + Vector2(-14, -22))
	draw_colored_polygon(hi, Color(0.5, 0.45, 0.39, 0.6))
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, Color(0.25, 0.21, 0.18), 6.0, true)
	for s in rock_spots:
		draw_circle(rock_center + Vector2(s.x, s.y), s.z, Color(0.33, 0.29, 0.25, 0.5))

	# 脱落后留下的白色印子
	for s in scars:
		var c := rock_center + Vector2(s.x, s.y)
		draw_circle(c, s.z * 0.95, Color(0.92, 0.9, 0.84, 0.35))
		draw_arc(c, s.z * 0.95, 0, TAU, 24, Color(0.95, 0.93, 0.88, 0.6), 2.0, true)

	for bn in barnacles:
		draw_barnacle(rock_center + bn.off + bn.wob, bn.r, bn.rot, bn.plates, bn.tint,
				1.0 - bn.hp / bn.hp_max, true)
	for d in debris:
		draw_barnacle(d.pos, d.r, d.rot, d.plates, d.tint, 1.0, false)
	for b in bits:
		var c := b.color
		c.a *= b.life / b.life_max
		draw_circle(b.pos, b.size, c)

	if touching:
		draw_arc(touch_pos, TOOL_RADIUS, 0, TAU, 40, Color(1, 1, 1, 0.35), 3.0, true)

	for p in popups:
		var c := p.color
		c.a = clamp(p.life / 0.4, 0.0, 1.0)
		draw_string(font, p.pos + Vector2(-200, 0), p.text, HORIZONTAL_ALIGNMENT_CENTER, 400, p.size, c)

	if show_hint:
		draw_string(font, Vector2(0, screen.y * 0.93), "Swipe to scrape the barnacles",
				HORIZONTAL_ALIGNMENT_CENTER, screen.x, 34, Color(1, 1, 1, 0.75))


func draw_barnacle(c: Vector2, r: float, rot: float, plates: int, tint: float, damage: float, shadow: bool) -> void:
	var base := Color(0.88, 0.86, 0.79) * tint
	base.a = 1.0
	if shadow:
		draw_circle(c + Vector2(r * 0.12, r * 0.2), r * 1.02, Color(0, 0, 0, 0.3))

	# 外圈的壳板：锯齿状多边形
	var outer := PackedVector2Array()
	var n := plates * 2
	for i in n:
		var a := rot + TAU * i / n
		var rr := r * (1.0 if i % 2 == 0 else 0.86)
		outer.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(outer, base)
	var closed := outer.duplicate()
	closed.append(outer[0])
	draw_polyline(closed, base.darkened(0.4), 2.0, true)
	for i in plates:
		var a := rot + TAU * i / plates
		var dv := Vector2(cos(a), sin(a))
		draw_line(c + dv * r * 0.45, c + dv * r * 0.93, base.darkened(0.25), 1.5, true)

	# 中间凸起和开口
	draw_circle(c, r * 0.5, base.lightened(0.12))
	var u := Vector2(cos(rot), sin(rot))
	var v := Vector2(-u.y, u.x)
	var mouth := PackedVector2Array([c + u * r * 0.3, c + v * r * 0.13, c - u * r * 0.3, c - v * r * 0.13])
	draw_colored_polygon(mouth, Color(0.17, 0.15, 0.14))

	# 快被刮掉时出现裂纹
	if damage > 0.45:
		var crack := base.darkened(0.6)
		var count := 1 + int((damage - 0.45) * 8.0)
		for i in count:
			var a := rot + 1.3 + i * 2.1
			var p0 := c + Vector2(cos(a), sin(a)) * r * 0.5
			var p1 := c + Vector2(cos(a + 0.35), sin(a + 0.35)) * r * 0.75
			var p2 := c + Vector2(cos(a + 0.1), sin(a + 0.1)) * r * 0.98
			draw_polyline(PackedVector2Array([p0, p1, p2]), crack, 1.6, true)


# ---------------- 音效：代码合成，不需要音频文件 ----------------
func play(stream: AudioStream, pitch: float, db: float) -> void:
	var p := players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = db
	p.play()


func make_wav(samples: PackedFloat32Array, rate: int) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clamp(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	return w


func make_pop_sound() -> AudioStreamWAV:
	# 低频“咚” + 清脆“咔”
	var rate := 22050
	var n := int(rate * 0.14)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / rate
		var f := 60.0 + 160.0 * exp(-t * 30.0)
		phase += TAU * f / rate
		var thump := sin(phase) * exp(-t * 35.0)
		var click := rng.randf_range(-1, 1) * exp(-t * 140.0)
		var crack := rng.randf_range(-1, 1) * exp(-absf(t - 0.018) * 400.0) * 0.6
		s[i] = thump * 0.75 + click * 0.55 + crack
	return make_wav(s, rate)


func make_scratch_sound() -> AudioStreamWAV:
	# 短促的高频摩擦声
	var rate := 22050
	var n := int(rate * 0.04)
	var s := PackedFloat32Array()
	s.resize(n)
	var prev := 0.0
	for i in n:
		var t := float(i) / rate
		var noise := rng.randf_range(-1, 1)
		s[i] = (noise - prev) * 0.35 * exp(-t * 80.0)
		prev = noise
	return make_wav(s, rate)
