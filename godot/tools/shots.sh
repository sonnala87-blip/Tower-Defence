#!/bin/bash
# PC·모바일 화면을 찍어 build/shots/ 에 저장 (리눅스 서버용, Godot 경로는 GODOT 환경 변수)
GODOT=${GODOT:-godot}
cd "$(dirname "$0")/.."
xvfb-run -a -s "-screen 0 1920x1080x24" $GODOT --path . --rendering-driver opengl3 -s res://tools/shots.gd -- --size=1920x1080 --tag=pc
xvfb-run -a -s "-screen 0 2400x1080x24" $GODOT --path . --rendering-driver opengl3 -s res://tools/shots.gd -- --size=2400x1080 --tag=mobile --touch
