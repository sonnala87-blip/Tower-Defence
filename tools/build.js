// 한 파일 빌드: 스크립트·스타일·에셋(GLB, PNG)을 모두 HTML 하나에 넣는다.
// 파일을 더블클릭(file://)으로 열어도 3D 모델이 보이고, 웹 페이지로 올리기도 쉽다.
// 실행: node tools/build.js [--cdn] [--out 경로]
//   --cdn : three.js 를 파일에 넣지 않고 인터넷(jsdelivr)에서 불러옴 (용량 약 600KB 감소)
"use strict";
var fs = require("fs"), path = require("path");
var ROOT = path.join(__dirname, "..");
var args = process.argv.slice(2);
var cdn = args.indexOf("--cdn") >= 0;
var oi = args.indexOf("--out");
var out = oi >= 0 ? path.resolve(args[oi + 1]) : path.join(ROOT, "dist", "세모귀디펜스.html");
var MIME = { ".glb": "model/gltf-binary", ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp" };

var M = require("../assets/manifest.js");
var data = {}, total = 0;
function embed(f) {
  if (!f || /^(data:|https?:)/.test(f)) return;
  var p = path.join(ROOT, M.basePath, f);
  if (!fs.existsSync(p)) { console.warn("없는 파일 건너뜀:", f); return; }
  var buf = fs.readFileSync(p);
  total += buf.length;
  data[f] = "data:" + (MIME[path.extname(f).toLowerCase()] || "application/octet-stream") + ";base64," + buf.toString("base64");
}
Object.keys(M.models).forEach(function (k) { embed(M.models[k].file); });
Object.keys(M.effects).forEach(function (k) { embed(M.effects[k].file); });
Object.keys(M.maps).forEach(function (k) { ["ground", "model", "backdrop"].forEach(function (x) { embed(M.maps[k][x]); }); });
Object.keys(M.icons).forEach(function (k) { embed(M.icons[k]); });
// 목록의 경로를 data: 주소로 바꾸는 작은 스크립트 (manifest.js 바로 뒤에 실행)
var patch = "(function(M,D){function f(o,k){if(o&&o[k]&&D[o[k]])o[k]=D[o[k]];}" +
  "Object.keys(M.models).forEach(function(k){f(M.models[k],'file');});" +
  "Object.keys(M.effects).forEach(function(k){f(M.effects[k],'file');});" +
  "Object.keys(M.maps).forEach(function(k){['ground','model','backdrop'].forEach(function(x){f(M.maps[k],x);});});" +
  "Object.keys(M.icons).forEach(function(k){f(M.icons,k);});})(window.ASSET_MANIFEST," + JSON.stringify(data) + ");";

var html = fs.readFileSync(path.join(ROOT, "index.html"), "utf8");
html = html.replace(/<link rel="stylesheet" href="([^"]+)">/g, function (m, href) {
  return "<style>\n" + fs.readFileSync(path.join(ROOT, href), "utf8") + "\n</style>";
});
html = html.replace(/<script src="([^"]+)"><\/script>/g, function (m, src) {
  if (src === "vendor/three.min.js" && cdn) return '<script src="https://cdn.jsdelivr.net/npm/three@0.149.0/build/three.min.js"></script>';
  var code = fs.readFileSync(path.join(ROOT, src), "utf8").replace(/<\/script/gi, "<\\/script");
  var extra = src === "assets/manifest.js" ? "\n" + patch : "";
  return "<script>\n" + code + extra + "\n</script>";
});
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, html);
console.log("만듦:", out, Math.round(fs.statSync(out).size / 1024) + "KB (에셋 " + Object.keys(data).length + "개, " + Math.round(total / 1024) + "KB)");
