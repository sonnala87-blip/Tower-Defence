// 바닥 타일 (MultiMesh 인스턴스 색)
shader_type spatial;
render_mode unshaded;
varying vec3 wn;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	float l = max(dot(normalize(wn), normalize(vec3(-0.4, 1.0, 0.6))), 0.0);
	float b = l < 0.25 ? 0.45 : (l < 0.6 ? 0.75 : 1.0);
	ALBEDO = COLOR.rgb * b;
}
