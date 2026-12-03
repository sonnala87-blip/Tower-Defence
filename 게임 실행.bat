@echo off
chcp 65001 >nul
rem 세모귀 디펜스 실행: 작은 웹 서버를 켜고 브라우저로 엽니다 (3D 모델 파일을 읽으려면 필요)
cd /d "%~dp0"
where python >nul 2>nul
if %errorlevel%==0 (
  start "" cmd /c "timeout /t 2 >nul & start http://localhost:8123/index.html"
  python -m http.server 8123
  goto :eof
)
where node >nul 2>nul
if %errorlevel%==0 (
  start "" cmd /c "timeout /t 4 >nul & start http://localhost:8123/index.html"
  npx --yes http-server -p 8123 -c-1
  goto :eof
)
echo 파이썬이나 Node 가 없어서 서버를 켤 수 없어요.
echo 대신 dist 폴더의 세모귀디펜스.html 을 더블클릭하세요.
pause
