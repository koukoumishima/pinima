// 地図を作る。'map' は index.html で付けた名前札（id）
// setView([緯度, 経度], ズーム) で、最初にどこをどれくらい寄って見せるか決める
// ここは駒場キャンパスあたり、ズーム16（キャンパスが見えるくらい）
const map = L.map('map').setView([35.6595, 139.6845], 0);

// 地図の絵（タイル）を OpenStreetMap から読み込む
// {z}/{x}/{y} は Leaflet が自動で埋めてくれる
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
}).addTo(map);

// 現在地を覚えておく変数。まだ取れていないので null（空っぽ）
let myLat = null;
let myLng = null;

// 状況表示の要素を取ってくる
const statusEl = document.getElementById('status');

// 現在地をブラウザに聞く
// 返事はすぐには来ないので、「成功したらこれ」「失敗したらこれ」という
// 関数を渡しておく。これをコールバック（後で呼んでもらう関数）と呼ぶ
navigator.geolocation.getCurrentPosition(
  // 成功したとき。position に緯度・経度が入っている
  (position) => {
    const lat = position.coords.latitude;
    const lng = position.coords.longitude;
    myLat = lat;
    myLng = lng;

    // 現在地に印を置く
    L.marker([lat, lng]).addTo(map)
      .bindPopup('Here')
      .openPopup();

    // 地図を現在地へ寄せる
    map.setView([lat, lng], 16);

    statusEl.textContent = '現在地を表示しています';
  },
  // 失敗したとき（許可されなかった、取得できなかった等）
  (error) => {
    statusEl.textContent = '現在地を取得できませんでした（許可を確認してください）';
  }
);

// ボタンが押されたらピンを置く
// addEventListener は「この出来事が起きたら、この関数を呼んで」という予約
document.getElementById('pin-button').addEventListener('click', () => {
  if (myLat === null) {
    statusEl.textContent = '現在地がまだ取れていません';
    return;
  }

  // 一言を聞く（仮の入力方法。あとでちゃんとした入力欄にする）
  const text = prompt('一言どうぞ');
  // 入力後にキーボードが残ることがあるので、フォーカスを外す
  if (document.activeElement) document.activeElement.blur();
  if (!text) return;

  // 現在地にピンを置いて、一言を表示する
  // まだ保存していないので、再読み込みすると消える
  L.marker([myLat, myLng]).addTo(map)
    .bindPopup(text)
    .openPopup();
});
