class_name VictoryTicker
extends Control

var ticker_text: String = ""
var ticker_font: Font = null
var scroll_speed: float = 58.0
var font_size: int = 22
var edge_fade_width: float = 10.0
var text_color := Color(0.0, 0.0, 0.0, 0.80)

var _elapsed: float = 0.0
var _text_width: float = 0.0
const COPY_GAP: float = 72.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	if ticker_font == null:
		ticker_font = ThemeDB.fallback_font
	_recalculate_width()
	queue_redraw()


func setup(text: String, font: Font) -> void:
	ticker_text = text
	ticker_font = font if font != null else ThemeDB.fallback_font
	_recalculate_width()
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()


func _recalculate_width() -> void:
	if ticker_font == null or ticker_text.is_empty():
		_text_width = 0.0
		return
	_text_width = ticker_font.get_string_size(ticker_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x


func _draw() -> void:
	if ticker_font == null or ticker_text.is_empty() or _text_width <= 0.0:
		return
	var cycle_width := _text_width + COPY_GAP
	var start_x := size.x - fmod(_elapsed * scroll_speed, cycle_width)
	while start_x > -cycle_width:
		_draw_text_copy(start_x)
		start_x -= cycle_width
	start_x = size.x - fmod(_elapsed * scroll_speed, cycle_width) + cycle_width
	while start_x < size.x:
		_draw_text_copy(start_x)
		start_x += cycle_width


func _draw_text_copy(start_x: float) -> void:
	var x := start_x
	var baseline := (size.y + float(font_size)) * 0.5 - 3.0
	for i in range(ticker_text.length()):
		var codepoint := ticker_text.unicode_at(i)
		var glyph_width := ticker_font.get_char_size(codepoint, font_size).x
		var center_x := x + glyph_width * 0.5
		if center_x >= 0.0 and center_x <= size.x:
			var left_alpha := smoothstep(0.0, edge_fade_width, center_x)
			var right_alpha := smoothstep(0.0, edge_fade_width, size.x - center_x)
			var color := text_color
			color.a *= minf(left_alpha, right_alpha)
			draw_char(ticker_font, Vector2(x, baseline), ticker_text.substr(i, 1), font_size, color)
		x += glyph_width
