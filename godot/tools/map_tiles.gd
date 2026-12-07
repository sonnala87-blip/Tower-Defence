extends SceneTree
## 모든 맵 × 난이도 판 크기의 칸 배치를 글자로 출력 (지을 칸·설 칸 규칙 확인용)
##   godot --headless --path . -s res://tools/map_tiles.gd            # 칸 그림 + 요약
##   godot --headless --path . -s res://tools/map_tiles.gd -- --brief # 요약만
## 기호: P 입구 포털  C 성  # 길(영웅·병사가 설 수 있음)  B 지을 수 있는 칸  T 나무·바위  . 못 짓는 풀밭

const GameDataScript := preload("res://scripts/autoload/game_data.gd")


func _init() -> void:
	var data := GameDataScript.load_json("res://data/balance.json")
	var brief := OS.get_cmdline_user_args().has("--brief")
	var camp := Campaign.new(data)
	var ids := []
	for m in camp.def.maps:
		ids.append(m.id)
	for m in data.maps:
		if not ids.has(m.id):
			ids.append(m.id)
	for id in ids:
		for d in camp.difficulties():
			var m := camp.map_def(id, d.id)
			var g := TDGame.new(data, "", m)
			var nb := 0
			var lines := []
			for y in range(g.rows):
				var row := ""
				for x in range(g.cols):
					var t := Vector2i(x, y)
					var ch := "."
					if g.portal_tiles.has(t):
						ch = "P"
					elif g.castle_tiles.has(t):
						ch = "C"
					elif g.is_path(x, y):
						ch = "#"
					elif g.is_blocked(x, y):
						ch = "T"
					elif g.is_build_tile(x, y):
						ch = "B"
					if g.is_build_tile(x, y):
						nb += 1
					row += ch
				lines.append(row)
			print("%s %s %dx%d  지을 칸 %d  설 칸 %d" % [id, d.id, g.cols, g.rows, nb, g.stand_set.size()])
			if not brief:
				for l in lines:
					print("  " + l)
	quit()
