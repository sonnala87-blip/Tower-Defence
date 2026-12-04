// 셀 셰이딩 (3단계 밝기) — 조명 계산 없이 고정된 해 방향으로 칠한다 (모바일에 가볍고 화면이 늘 같은 느낌)
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0); // a = 섞는 정도 (상태 색, 피격 번쩍임)
uniform vec3 steps = vec3(0.45, 0.75, 1.0);
uniform bool use_vertex_color = false;

varying vec3 wn;
varying vec4 vcol;

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcol = COLOR;
}

void fragment() {
	vec3 base = albedo.rgb;
	if (use_tex) base *= texture(albedo_tex, UV).rgb;
	if (use_vertex_color) base *= vcol.rgb;
	vec3 sun = normalize(vec3(-0.4, 1.0, 0.6));
	float l = max(dot(normalize(wn), sun), 0.0);
	float b = l < 0.25 ? steps.x : (l < 0.6 ? steps.y : steps.z);
	float hemi = mix(0.86, 1.04, normalize(wn).y * 0.5 + 0.5);
	vec3 col = base * b * hemi;
	ALBEDO = mix(col, tint.rgb, tint.a);
}
