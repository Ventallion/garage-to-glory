extends RefCounted
## The game's soft, clean UI look: cream cards with round corners and soft
## shadows, a teal accent, and the Inter font (SIL Open Font License,
## assets/fonts/inter/OFL.txt). Everything is built in code so screens and
## tests need no imported theme resource.

const INK := Color("2f3a4a")
const MUTED := Color("6b7686")
const CARD := Color("fbf6ee")
const SOFT := Color("efe6d7")
const LINE := Color("e7ddcd")
const ACCENT := Color("3fa7a0")
const CORAL := Color("f0806a")
const GOLD := Color("e0a21c")
const LILAC := Color("9a7fd9")
const SKY := Color("7fa6d9")
const BAD := Color("d0574a")
const GOOD := Color("2f8f62")

const FONT_DIR := "res://assets/fonts/inter/"

static var _fonts: Dictionary = {}


## Inter at a weight: "Regular", "Medium", "SemiBold", "Bold" or "ExtraBold".
static func font(weight := "Medium") -> Font:
	if not _fonts.has(weight):
		var f := FontFile.new()
		var err := f.load_dynamic_font(FONT_DIR + "Inter-%s.otf" % weight)
		if err != OK:
			return ThemeDB.fallback_font
		# Distance-field glyphs stay sharp when the game screen's UI is scaled.
		f.multichannel_signed_distance_field = true
		f.msdf_pixel_range = 12
		f.msdf_size = 48
		_fonts[weight] = f
	return _fonts[weight]


static func box(bg: Color, radius := 12, pad := Vector2(14, 9), shadow := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	s.anti_aliasing = true
	if shadow > 0:
		s.shadow_color = Color(0.08, 0.1, 0.16, 0.28)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 4)
	return s


## Card background for floating panels.
static func card(pad := 18, radius := 18) -> StyleBoxFlat:
	return box(CARD, radius, Vector2(pad, pad - 2), 14)


static func make() -> Theme:
	var t := Theme.new()
	t.default_font = font("Medium")
	t.default_font_size = 15
	for type in ["Label", "Button", "OptionButton", "LineEdit", "CheckBox", "RichTextLabel", "PopupMenu"]:
		t.set_color("font_color", type, INK)
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_font("bold_font", "RichTextLabel", font("Bold"))
	t.set_stylebox("panel", "PanelContainer", card())

	# Buttons: soft beige, teal when pressed or toggled on.
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, box(SOFT))
		t.set_stylebox("hover", type, box(SOFT.lightened(0.35)))
		t.set_stylebox("pressed", type, box(ACCENT))
		t.set_stylebox("hover_pressed", type, box(ACCENT.lightened(0.1)))
		t.set_stylebox("disabled", type, box(Color(SOFT, 0.55)))
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_color("font_hover_color", type, INK)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_hover_pressed_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, INK)
		t.set_color("font_disabled_color", type, Color(INK, 0.4))
		t.set_font("font", type, font("SemiBold"))
	t.set_color("font_hover_color", "PopupMenu", ACCENT)
	t.set_stylebox("panel", "PopupMenu", box(CARD, 12, Vector2(8, 8), 10))
	t.set_stylebox("hover", "PopupMenu", box(SOFT, 8))

	t.set_stylebox("normal", "LineEdit", box(Color.WHITE, 10, Vector2(12, 8)))
	t.set_stylebox("focus", "LineEdit", box(Color.WHITE, 10, Vector2(12, 8)))
	t.set_color("font_placeholder_color", "LineEdit", Color(INK, 0.4))
	t.set_color("caret_color", "LineEdit", INK)

	var track := box(LINE, 6, Vector2.ZERO)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	t.set_stylebox("background", "ProgressBar", track)
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, 6, Vector2.ZERO))
	t.set_color("font_color", "ProgressBar", Color(0, 0, 0, 0))
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT, 6, Vector2(0, 5)))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT.lightened(0.15), 6, Vector2(0, 5)))
	t.set_icon("grabber", "HSlider", knob(ACCENT))
	t.set_icon("grabber_highlight", "HSlider", knob(ACCENT.lightened(0.15)))
	t.set_stylebox("panel", "TooltipPanel", box(INK, 8, Vector2(10, 6)))
	t.set_color("font_color", "TooltipLabel", CARD)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	return t


## A round slider knob.
static func knob(c: Color) -> ImageTexture:
	return svg_texture('<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22"><circle cx="11" cy="11" r="9" fill="#%s" stroke="#fbf6ee" stroke-width="3"/></svg>' % c.to_html(false))


static func svg_texture(svg: String, scale := 1.0) -> ImageTexture:
	var img := Image.new()
	img.load_svg_from_string(svg, scale)
	return ImageTexture.create_from_image(img)


## Menu icons, drawn white, as textures.
const ICONS := {
	"build": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round"><path d="M4 20l9-9"/><path d="M11 5l4-2 6 6-2 4-3-3-2 2-3-3 2-2z" fill="#fff"/></svg>',
	"team": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="#fff"><circle cx="9" cy="8" r="3.5"/><circle cx="17" cy="9" r="2.8"/><path d="M2 20c0-4 3-6.5 7-6.5s7 2.5 7 6.5z"/><path d="M15 14c3.5 0 7 1.5 7 5.5h-5c0-2-.8-4-2-5.5z"/></svg>',
	"games": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="#fff"><rect x="2" y="7" width="20" height="11" rx="5"/><circle cx="16" cy="11" r="1.4" fill="#9a7fd9"/><circle cx="18.5" cy="13.5" r="1.4" fill="#9a7fd9"/><rect x="6" y="11.6" width="5" height="1.8" fill="#9a7fd9"/><rect x="7.6" y="10" width="1.8" height="5" fill="#9a7fd9"/></svg>',
	"research": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="#fff"><path d="M9 2h6v2h-1v5l6 10c.6 1.2-.2 3-1.6 3H5.6C4.2 22 3.4 20.2 4 19l6-10V4H9z"/></svg>',
	"money": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10" fill="#fff"/><path d="M14.8 8.6c-.6-.8-1.6-1.2-2.8-1.2-1.6 0-2.8.8-2.8 2.1 0 3 5.8 1.6 5.8 4.6 0 1.4-1.3 2.3-3 2.3-1.3 0-2.4-.5-3-1.4M12 5.6v12.8" stroke="#e0a21c" stroke-width="2" fill="none" stroke-linecap="round"/></svg>',
	"media": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24"><rect x="3" y="9" width="18" height="11" rx="2" fill="#fff"/><path d="M3.6 8.2 19.4 4l.6 2.2L4.2 10.4z" fill="#fff"/><path d="M7 5.9l2.2 3M11.6 4.7l2.2 3M16 3.5l2 3" stroke="#e07fb0" stroke-width="1.6"/><path d="M10 12.3v5l4.3-2.5z" fill="#e07fb0"/></svg>',
	"news": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="#fff"><rect x="3" y="4" width="18" height="16" rx="3"/><rect x="6" y="8" width="12" height="2" fill="#7fa6d9"/><rect x="6" y="12" width="8" height="2" fill="#7fa6d9"/></svg>',
}


static func icon(name: String) -> ImageTexture:
	return svg_texture(ICONS[name])


## Small glyphs for chips and buttons, drawn in one colour (COLOR is replaced).
const GLYPHS := {
	"fans": '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><path fill="COLOR" d="M12 21s-8-5.2-8-11a4.5 4.5 0 0 1 8-2.8A4.5 4.5 0 0 1 20 10c0 5.8-8 11-8 11z"/></svg>',
	"research": '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><path fill="COLOR" d="M9 2h6v2h-1v5l6 10c.6 1.2-.2 3-1.6 3H5.6C4.2 22 3.4 20.2 4 19l6-10V4H9z"/></svg>',
	"calendar": '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="16" rx="3" fill="COLOR"/><rect x="6" y="10" width="12" height="2" fill="#fbf6ee"/><rect x="7" y="2" width="2.4" height="5" rx="1" fill="COLOR"/><rect x="14.6" y="2" width="2.4" height="5" rx="1" fill="COLOR"/></svg>',
	"pause": '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24"><rect x="5" y="4" width="5" height="16" rx="1.5" fill="COLOR"/><rect x="14" y="4" width="5" height="16" rx="1.5" fill="COLOR"/></svg>',
	"play1": '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24"><path d="M7 4l13 8-13 8z" fill="COLOR"/></svg>',
	"play2": '<svg xmlns="http://www.w3.org/2000/svg" width="22" height="16" viewBox="0 0 33 24"><path d="M3 4l13 8-13 8zM16 4l13 8-13 8z" fill="COLOR"/></svg>',
	"play3": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="16" viewBox="0 0 42 24"><path d="M2 4l12 8-12 8zM14 4l12 8-12 8zM26 4l12 8-12 8z" fill="COLOR"/></svg>',
	"close": '<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24"><path d="M5 5l14 14M19 5L5 19" stroke="COLOR" stroke-width="3.4" stroke-linecap="round"/></svg>',
	"star": '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24"><path fill="COLOR" d="M12 2.5l2.9 6.1 6.6.8-4.9 4.6 1.3 6.6L12 17.3l-5.9 3.3 1.3-6.6-4.9-4.6 6.6-.8z"/></svg>',
	"coin": '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10" fill="COLOR"/><path d="M14.8 8.6c-.6-.8-1.6-1.2-2.8-1.2-1.6 0-2.8.8-2.8 2.1 0 3 5.8 1.6 5.8 4.6 0 1.4-1.3 2.3-3 2.3-1.3 0-2.4-.5-3-1.4M12 5.6v12.8" stroke="#fbf6ee" stroke-width="2" fill="none" stroke-linecap="round"/></svg>',
}
static var _glyph_cache := {}


static func glyph(name: String, color: Color, scale := 1.0) -> ImageTexture:
	var key := "%s/%s/%s" % [name, color.to_html(false), scale]
	if not _glyph_cache.has(key):
		_glyph_cache[key] = svg_texture(GLYPHS[name].replace("COLOR", "#" + color.to_html(false)), scale)
	return _glyph_cache[key]


## A menu icon on a small coloured disc, for card headers.
static func badge(name: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(color, 999, Vector2(7, 7)))
	var t := TextureRect.new()
	t.texture = svg_texture(ICONS[name], 0.8)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	p.add_child(t)
	return p


## A round "x" close button.
static func close_button() -> Button:
	var b := Button.new()
	b.icon = glyph("close", MUTED)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(34, 34)
	b.tooltip_text = "Close"
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", box(SOFT, 999, Vector2(8, 8)))
	b.add_theme_stylebox_override("hover", box(LINE, 999, Vector2(8, 8)))
	b.add_theme_stylebox_override("pressed", box(LINE, 999, Vector2(8, 8)))
	return b


## A card header: icon badge, title and an optional close button.
static func header(title: String, icon_name: String, color: Color, on_close: Callable = Callable()) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	if icon_name != "":
		var b := badge(icon_name, color)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
	var l := Label.new()
	l.text = title
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 21)
	l.add_theme_font_override("font", font("Bold"))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	if on_close.is_valid():
		var x := close_button()
		x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		x.pressed.connect(on_close)
		row.add_child(x)
	return row


## A small grey caps label that sits above a field.
static func field_label(text: String) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_font_override("font", font("SemiBold"))
	l.add_theme_color_override("font_color", MUTED)
	return l


## A row of five stars, the first n filled.
static func stars(n: int, color := GOLD) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	for i in 5:
		var t := TextureRect.new()
		t.texture = glyph("star", color if i < n else LINE)
		t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(t)
	return row


## A round, coloured icon button for the corner menu.
static func round_button(name: String, color: Color) -> Button:
	var b := Button.new()
	b.icon = icon(name)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(58, 58)
	b.toggle_mode = true
	var n := box(color, 29, Vector2(14, 14), 8)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", box(color.lightened(0.12), 29, Vector2(14, 14), 10))
	var on := box(color.darkened(0.12), 29, Vector2(14, 14), 4)
	on.border_color = CARD
	on.set_border_width_all(3)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	return b


## Text drawn straight over the 3D view: light with a dark outline.
static func over_label(l: Label) -> void:
	l.add_theme_color_override("font_color", CARD)
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.12, 0.18, 0.75))
	l.add_theme_constant_override("outline_size", 5)


## A filled accent button (the main action on a card).
static func primary(b: Button, color := ACCENT) -> Button:
	b.add_theme_stylebox_override("normal", box(color))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.1)))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.1)))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	return b


## A pill-shaped toggle (studio switcher, tabs, tools).
static func pill(b: Button) -> Button:
	b.add_theme_stylebox_override("normal", box(CARD, 999, Vector2(16, 8), 8))
	b.add_theme_stylebox_override("hover", box(Color.WHITE, 999, Vector2(16, 8), 8))
	b.add_theme_stylebox_override("pressed", box(ACCENT, 999, Vector2(16, 8), 8))
	b.add_theme_stylebox_override("hover_pressed", box(ACCENT.lightened(0.1), 999, Vector2(16, 8), 8))
	b.add_theme_stylebox_override("disabled", box(Color(CARD, 0.7), 999, Vector2(16, 8), 8))
	return b
