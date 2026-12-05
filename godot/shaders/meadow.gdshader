// 보드 둘레 풀밭 (G1e). 그림을 거울처럼 뒤집어 이어 붙여 이음매를 숨김
shader_type spatial;
render_mode unshaded;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 tiles = vec2(4.0, 3.0);
uniform vec3 tint = vec3(1.0);
void fragment() {
	vec2 uv = UV * tiles;
	vec2 m = 1.0 - abs(mod(uv, 2.0) - 1.0);
	ALBEDO = texture(tex, m).rgb * tint;
}
