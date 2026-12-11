shader_type canvas_item;

#include "res://resource/default/shader/gdshaderinc/scifi_hud.gdshaderinc"

void fragment() {
	COLOR = compute_scifi_overlay(UV, TIME);
}