// 地図を作る。'map' は index.html で付けた名前札（id）
// setView([緯度, 経度], ズーム) で、最初にどこをどれくらい寄って見せるか決める
// ここは駒場キャンパスあたり、ズーム16（キャンパスが見えるくらい）
const map = L.map('map').setView([35.6595, 139.6845], 16);

// 地図の絵（タイル）を OpenStreetMap から読み込む
// {z}/{x}/{y} は Leaflet が自動で埋めてくれる
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
}).addTo(map);
