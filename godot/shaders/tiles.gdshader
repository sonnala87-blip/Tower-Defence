// 바닥 타일 (MultiMesh 인스턴스 색). G1e: 카툰 칸 - 윗면 가장자리 밝은 테, 옆면은 어둡게
// 인스턴스 색 알파 0 = 못 짓는 풀밭: 테 없이 평평하게 (지을 수 있는 길 옆 한 줄만 칸처럼 보임)
shader_type spatial;
render_mode unshaded;
varying vec3 wn;
varying vec3 lp;
void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lp = VERTEX;
}
void fragment() {
	float l = max(dot(normalize(wn), normalize(vec3(-0.4, 1.0, 0.6))), 0.0);
	float b = l < 0.25 ? 0.45 : (l < 0.6 ? 0.72 : 1.0);
	vec3 c = COLOR.rgb * b;
	if (wn.y > 0.5 && COLOR.a > 0.5) {
		// 윗면: 가장자리 띠는 밝게, 그 안쪽 얇은 선은 살짝 어둡게 (통통한 판 느낌)
		float e = 0.5 * 0.92 - max(abs(lp.x), abs(lp.z));
		if (e < 0.045) {
			c = mix(c, vec3(1.0), 0.28);
		} else if (e < 0.06) {
			c *= 0.9;
		}
	}
	ALBEDO = c;
}
