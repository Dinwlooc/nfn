shader_type canvas_item;

#include "res://resource/default/shader/gdshaderinc/scifi_card_back.gdshaderinc"

void fragment() {
	COLOR = compute_scifi_card_back(texture(TEXTURE, UV), UV, TIME);
}