extends RefCounted
## A studio's own theme: one accent, a neutral tint and a mode; the rest is derived as the built-in
## themes are, with contrast checked against WCAG minimums. A port of Unreal's BH_ThemeRecipe
## (itself Unity's ThemeRecipe and ColorMath), keeping its arithmetic: every intermediate colour
## quantised to 8 bits, round-half-to-even, so a theme comes out the same on every engine.
## Returns the stylesheet's --bh-* tokens, which the report form takes as its theme.

## Accent and semantic marks against their ground.
const COMPONENT_MIN := 3.0
## Text on the accent.
const ON_ACCENT_MIN := 4.5
## Secondary text against surface.
const MUTED_MIN := 4.5
## Body text against surface.
const TEXT_MIN := 7.0
const MAX_STEPS := 40
const STEP := 3.0
const DARK_BACKDROP_ALPHA := 0.82
const LIGHT_BACKDROP_ALPHA := 0.86
## Weights of the first colour in the derived mixes.
const FIELD_SINK := 0.62
const FIELD_HI_SINK := 0.88
const FIELD_HI_TINT := 0.05
const SURFACE_HI_WEIGHT := 0.84
const BAR_SINK := 0.60
const OK_SEED := Color8(0x5B, 0xC4, 0x89)
const WARN_SEED := Color8(0xE9, 0xB9, 0x49)
const ERR_SEED := Color8(0xE5, 0x48, 0x4D)
const COOL_NEUTRAL := Color8(0x1C, 0x21, 0x31)
const BUILT_IN_RADIUS := 10.0
const CHANNEL_MAX := 255.0
const EPSILON := 1e-6
const DEGREES := 360.0
const PERCENT := 100.0
## The built-in themes as Derive makes them: accent, neutral tint, dark.
const BUILT_INS := {
	"Dark": [Color8(0xFF, 0x7A, 0x59), COOL_NEUTRAL, true],
	"Light": [Color8(0xE0, 0x60, 0x3F), COOL_NEUTRAL, false],
	"Neutral": [Color8(0xC9, 0xCE, 0xD8), COOL_NEUTRAL, true],
	"Ocean": [Color8(0x4F, 0x8C, 0xFF), Color8(0x4F, 0x8C, 0xFF), true],
	"Forest": [Color8(0x4F, 0xB3, 0x7A), Color8(0x4F, 0xB3, 0x7A), true],
	"Violet": [Color8(0x9B, 0x7B, 0xFF), Color8(0x9B, 0x7B, 0xFF), true],
}


## The tokens of a theme derived from an accent, a neutral tint (only its hue is used) and a mode.
static func derive(accent: Color, neutral_tint: Color, dark: bool, radius := BUILT_IN_RADIUS) -> Dictionary:
	var accent_hue := _to_hsl(accent).x
	var nh := _to_hsl(neutral_tint).x
	var ground: Color
	var surface: Color
	var line: Color
	var text: Color
	var muted: Color
	if dark:
		ground = _hsl(nh, 18, 13)
		surface = _hsl(nh, 16, 21)
		line = _hsl(nh, 14, 30)
		text = _hsl(nh, 14, 91)
		muted = _hsl(nh, 8, 66)
	else:
		ground = _hsl(nh, 24, 98)
		surface = _hsl(nh, 18, 94)
		line = _hsl(nh, 14, 84)
		text = _hsl(nh, 26, 13)
		muted = _hsl(nh, 8, 40)
	text = _ensure_contrast(text, surface, TEXT_MIN, dark)
	muted = _ensure_contrast(muted, surface, MUTED_MIN, dark)
	var accent_out := _ensure_contrast(_quantised(accent), ground, COMPONENT_MIN, dark)
	var field := _mix(ground, Color.BLACK, FIELD_SINK) if dark else Color.WHITE
	var field_hi := _mix(ground, Color.BLACK, FIELD_HI_SINK) if dark else _mix(accent_out, Color.WHITE, FIELD_HI_TINT)
	var scrim := ground
	scrim.a = _quantise(DARK_BACKDROP_ALPHA if dark else LIGHT_BACKDROP_ALPHA) / CHANNEL_MAX
	return {
		"--bh-ground": _hex(ground),
		"--bh-surface": _hex(surface),
		"--bh-surface-hi": _hex(_mix(surface, text, SURFACE_HI_WEIGHT)),
		"--bh-line": _hex(line),
		"--bh-text": _hex(text),
		"--bh-muted": _hex(muted),
		"--bh-accent": _hex(accent_out),
		"--bh-on-accent": _hex(_pick_on_accent(accent_hue, accent_out)),
		"--bh-ok": _hex(_ensure_contrast(OK_SEED, surface, COMPONENT_MIN, dark)),
		"--bh-warn": _hex(_ensure_contrast(WARN_SEED, surface, COMPONENT_MIN, dark)),
		"--bh-err": _hex(_ensure_contrast(ERR_SEED, surface, COMPONENT_MIN, dark)),
		"--bh-field": _hex(field),
		"--bh-field-hi": _hex(field_hi),
		"--bh-bar": _hex(_mix(ground, Color.BLACK, BAR_SINK) if dark else surface),
		"--bh-scrim": _hex(scrim, true),
		"--bh-radius": str(snappedf(radius, 1.0)).trim_suffix(".0"),
	}


static func built_in(theme_name: String) -> Dictionary:
	var recipe: Array = BUILT_INS[theme_name]
	return derive(recipe[0], recipe[1], recipe[2])


## Round half to even, then to a byte, as the other engines quantise.
static func _quantise(v: float) -> int:
	var scaled := v * CHANNEL_MAX
	var floor_value := floorf(scaled)
	var fraction := scaled - floor_value
	var rounded := floor_value + 1.0 if fraction > 0.5 else floor_value
	if fraction == 0.5 and int(floor_value) % 2 != 0:
		rounded = floor_value + 1.0
	return clampi(int(rounded), 0, int(CHANNEL_MAX))


static func _quantised(c: Color) -> Color:
	return Color8(_quantise(c.r), _quantise(c.g), _quantise(c.b))


## Hue in degrees, saturation and lightness in percent.
static func _to_hsl(c: Color) -> Vector3:
	var mx := maxf(c.r, maxf(c.g, c.b))
	var mn := minf(c.r, minf(c.g, c.b))
	var l := (mx + mn) / 2.0
	var h := 0.0
	var s := 0.0
	var d := mx - mn
	if d > EPSILON:
		s = d / (2.0 - mx - mn) if l > 0.5 else d / (mx + mn)
		if mx == c.r:
			h = (c.g - c.b) / d + (6.0 if c.g < c.b else 0.0)
		elif mx == c.g:
			h = (c.b - c.r) / d + 2.0
		else:
			h = (c.r - c.g) / d + 4.0
		h /= 6.0
	return Vector3(h * DEGREES, s * PERCENT, l * PERCENT)


static func _hue_to_channel(p: float, q: float, t: float) -> float:
	if t < 0.0:
		t += 1.0
	if t > 1.0:
		t -= 1.0
	if t < 1.0 / 6.0:
		return p + (q - p) * 6.0 * t
	if t < 1.0 / 2.0:
		return q
	if t < 2.0 / 3.0:
		return p + (q - p) * (2.0 / 3.0 - t) * 6.0
	return p


static func _from_hsl(h: float, s: float, l: float) -> Color:
	h = fmod(fmod(h, DEGREES) + DEGREES, DEGREES) / DEGREES
	s = clampf(s, 0.0, PERCENT) / PERCENT
	l = clampf(l, 0.0, PERCENT) / PERCENT
	if s <= EPSILON:
		return Color(l, l, l)
	var q := l * (1.0 + s) if l < 0.5 else l + s - l * s
	var p := 2.0 * l - q
	return Color(_hue_to_channel(p, q, h + 1.0 / 3.0), _hue_to_channel(p, q, h), _hue_to_channel(p, q, h - 1.0 / 3.0))


static func _hsl(h: float, s: float, l: float) -> Color:
	return _quantised(_from_hsl(h, s, l))


static func _linear(channel: float) -> float:
	return channel / 12.92 if channel <= 0.03928 else pow((channel + 0.055) / 1.055, 2.4)


static func _luminance(c: Color) -> float:
	return 0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b)


static func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _mix(a: Color, b: Color, weight_of_a: float) -> Color:
	var w := clampf(weight_of_a, 0.0, 1.0)
	return _quantised(Color(a.r * w + b.r * (1.0 - w), a.g * w + b.g * (1.0 - w), a.b * w + b.b * (1.0 - w)))


## Nudge the foreground's lightness (up on dark themes, down on light) until it clears target.
static func _ensure_contrast(foreground: Color, background: Color, target: float, dark: bool) -> Color:
	var fg := _to_hsl(foreground)
	var l := fg.z
	for i in MAX_STEPS:
		if _contrast(_from_hsl(fg.x, fg.y, l), background) >= target:
			return _hsl(fg.x, fg.y, l)
		l += STEP if dark else -STEP
		if l >= PERCENT or l <= 0.0:
			break
	return _hsl(fg.x, fg.y, clampf(l, 0.0, PERCENT))


## A hue-tinted near-black or near-white if it reads on the accent, else pure black or white.
static func _pick_on_accent(hue: float, accent: Color) -> Color:
	for tinted in [_hsl(hue, 40, 8), _hsl(hue, 20, 97)]:
		if _contrast(tinted, accent) >= ON_ACCENT_MIN:
			return tinted
	return Color.BLACK if _contrast(Color.BLACK, accent) >= _contrast(Color.WHITE, accent) else Color.WHITE


static func _hex(c: Color, with_alpha := false) -> String:
	return "#" + c.to_html(with_alpha).to_upper()
