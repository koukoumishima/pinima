// 地図を作る。'map' は index.html で付けた名前札（id）
// setView([緯度, 経度], ズーム) で、最初にどこをどれくらい寄って見せるか決める
// ここは駒場キャンパスあたり、ズーム16（キャンパスが見えるくらい）
const map = L.map('map', {
  zoomControl: false,
  worldCopyJump: true, // 世界を一周してもピンが付いてくる
  maxBounds: [[-85, -180], [85, 180]],
  maxBoundsViscosity: 1.0
}).setView([35.6595, 139.6845], 16);

// 地図の絵（タイル）を OpenStreetMap から読み込む
// {z}/{x}/{y} は Leaflet が自動で埋めてくれる
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '&copy; OpenStreetMap contributors', maxZoom: 19 }).addTo(map);


// 状況表示の要素を取ってくる
const statusEl = document.getElementById('status');

// Supabase への接続。publishable キーは公開してよい鍵
// （誰が何を見られるかはデータベース側のルール RLS で守る）
const supabaseClient = supabase.createClient(
  'https://yrpedoegvdmlwdlapbbo.supabase.co',
  'sb_publishable_TV0-DiboWmoNrepUkyReLQ_efnHXUfT'
);

// 見たピンを自分のスマホだけに覚える
const seenPins = new Set(JSON.parse(localStorage.getItem('pinima_seen') || '[]'));
function markSeen(id) {
  seenPins.add(id);
  localStorage.setItem('pinima_seen', JSON.stringify([...seenPins].slice(-500)));
}

// 経過時間を「12分前」の形にする
function timeAgo(iso) {
  const min = Math.floor((Date.now() - new Date(iso).getTime()) / 60000);
  if (min < 1) return 'たった今';
  if (min < 60) return min + '分前';
  return Math.floor(min / 60) + '時間前';
}

// ピンを地図に置く。ラベルで一目で分かるようにする
function addPinToMap(pin, photoUrl, author, avatarUrl, reactions) {
  const label = pin.body ? pin.body.slice(0, 14) : '写真';
  const icon = L.divIcon({
    className: '',
    html: '<div class="pin-marker' + (pin.photo_path ? ' photo' : '') + '"></div>',
    iconSize: [0, 0],
    iconAnchor: [0, 0]
  });
  const marker = L.marker([pin.lat, pin.lng], { icon }).addTo(map);
  const el = marker.getElement() && marker.getElement().querySelector('.pin-marker');
  if (el) {
    if (seenPins.has(pin.id)) el.classList.add('seen');
    const bubble = document.createElement('div'); bubble.className = 'pin-bubble';
    const img = document.createElement('img'); img.src = avatarUrl || '';
    const span = document.createElement('span'); span.className = 'pin-label'; span.textContent = label;
    bubble.append(img, span);
    if (photoUrl) {
      const thumb = document.createElement('img'); thumb.className = 'pin-thumb'; thumb.src = photoUrl;
      bubble.appendChild(thumb);
    }
    const tip = document.createElement('div'); tip.className = 'pin-tip';
    el.append(bubble, tip);
  }
  marker.on('click', () => {
    markSeen(pin.id);
    const el = marker.getElement() && marker.getElement().querySelector('.pin-marker');
    if (el) el.classList.add('seen');
  });
  marker.on('popupopen', () => {
    markSeen(pin.id);
    const el = marker.getElement() && marker.getElement().querySelector('.pin-marker');
    if (el) el.classList.add('seen');
  });
  const div = document.createElement('div');
  const head = document.createElement('div'); head.className = 'pin-popup-head';
  const img = document.createElement('img'); img.src = avatarUrl || '';
  const nameWrap = document.createElement('div');
  const name = document.createElement('div'); name.className = 'pin-popup-name';
  name.textContent = author ? author.display_name : '名前未設定';
  const time = document.createElement('div'); time.className = 'pin-popup-time';
  time.textContent = timeAgo(pin.created_at);
  nameWrap.append(name, time); head.append(img, nameWrap); div.appendChild(head);
  const body = document.createElement('div'); body.className='pin-popup-body'; body.textContent = pin.body; div.appendChild(body);
  if (photoUrl) {
    const pimg = document.createElement('img'); pimg.src = photoUrl; pimg.className = 'pin-photo';
    div.appendChild(pimg);
  }
  const cbox = document.createElement('div'); cbox.className = 'pin-comments';
  const pinComments = (window.__pinComments || []).filter(c => c.pin_id === pin.id);
  for (const c of pinComments) {
    const row = document.createElement('div'); row.className = 'pin-comment';
    const b = document.createElement('b'); b.textContent = c.authorName || '';
    const s = document.createElement('span'); s.textContent = c.body;
    row.append(b, s); cbox.appendChild(row);
  }
  const form = document.createElement('div'); form.className = 'pin-comment-form';
  const input = document.createElement('input'); input.placeholder = 'コメント'; input.maxLength = 200;
  const send = document.createElement('button'); send.textContent = '送る';
  send.addEventListener('click', async () => {
    const text = input.value.trim(); if (!text) return;
    await supabaseClient.from('comments').insert({ pin_id: pin.id, user_id: currentUser.id, body: text });
    loadPins();
  });
  form.append(input, send); cbox.appendChild(form);
  div.appendChild(cbox);
  if (currentUser && pin.user_id === currentUser.id) {
    const del = document.createElement('button'); del.className = 'pin-delete'; del.textContent = 'このピンを消す';
    del.addEventListener('click', async () => {
      await supabaseClient.from('pins').delete().eq('id', pin.id);
      loadPins();
    });
    div.appendChild(del);
  }
  marker.bindPopup(div);
  pinMarkers.push(marker);
  return marker;
}

let pinMarkers = [];
async function loadPins() {
  for (const m of pinMarkers) map.removeLayer(m);
  pinMarkers = [];
  const { data, error } = await supabaseClient
    .from('pins').select('*').gt('expires_at', new Date().toISOString());
  if (error) {
    statusEl.textContent = currentUser ? 'ピンの読み込みに失敗しました' : 'ログインすると友達のピンが見えます';
    return;
  }
  const paths = data.filter(p => p.photo_path).map(p => p.photo_path);
  const urlByPath = {};
  if (paths.length) {
    const { data: signed } = await supabaseClient.storage.from('pin-photos').createSignedUrls(paths, 3600);
    (signed || []).forEach(s => { if (s.signedUrl) urlByPath[s.path] = s.signedUrl; });
  }
  const authorIds = [...new Set(data.map(p => p.user_id).filter(Boolean))];
  let profiles = [];
  if (authorIds.length) {
    const res = await supabaseClient.from('profiles').select('*').in('id', authorIds);
    profiles = res.data || [];
  }
  const avatarById = {};
  for (const p of profiles) {
    if (p.avatar_path) {
      const { data: signed } = await supabaseClient.storage.from('avatars').createSignedUrl(p.avatar_path, 3600);
      if (signed) avatarById[p.id] = signed.signedUrl;
    }
  }
  const { data: reactions } = await supabaseClient.from('reactions').select('*');
  const { data: comments } = await supabaseClient.from('comments').select('*').order('created_at');
  const commentAuthorIds = [...new Set((comments || []).map(c => c.user_id))];
  let commentProfiles = profiles;
  const missing = commentAuthorIds.filter(id => !profiles.some(p => p.id === id));
  if (missing.length) {
    const res = await supabaseClient.from('profiles').select('*').in('id', missing);
    commentProfiles = profiles.concat(res.data || []);
  }
  window.__pinComments = (comments || []).map(c => ({
    ...c,
    authorName: (commentProfiles.find(p => p.id === c.user_id) || {}).display_name || '名前未設定'
  }));
  const visible = data.filter(p => !window.__friendFilter || p.user_id === window.__friendFilter);
  // 近いピン同士は表示だけ少しずらして扇状に並べる
  const placed = [];
  for (const pin of visible) {
    let displayPin = pin;
    const near = placed.filter(q => Math.abs(q.lat - pin.lat) < 0.0006 && Math.abs(q.lng - pin.lng) < 0.0006);
    if (near.length) {
      const angle = near.length * 2.4;
      const r = 0.00028 * Math.ceil(near.length / 3);
      displayPin = { ...pin, lat: pin.lat + Math.sin(angle) * r, lng: pin.lng + Math.cos(angle) * r };
    }
    placed.push(displayPin);
    addPinToMap(displayPin, urlByPath[pin.photo_path], profiles.find(p => p.id === pin.user_id), avatarById[pin.user_id], reactions || []);
  }
}

// 現在地を覚えておく変数。まだ取れていないので null（空っぽ）
let myLat = null;
let myLng = null;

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
    L.marker([lat, lng], { icon: L.divIcon({ className: '', html: '<div class="my-location-dot"></div>', iconSize: [0,0], iconAnchor: [0,0] }) }).addTo(map);

    // 地図を現在地へ寄せる
    map.setView([lat, lng], 16);

    statusEl.textContent = '';
  },
  // 失敗したとき（許可されなかった、取得できなかった等）
  (error) => {
    statusEl.textContent = '現在地を取得できませんでした（許可を確認してください）';
  }
);

// 写真を縮小して描き直す（位置情報などの裏データが消える）
async function shrinkPhoto(file) {
  // 大きい写真でも固まらないよう、ブラウザに縮小しながら読ませる
  try {
    const bitmap = await createImageBitmap(file, { resizeWidth: 1200, resizeQuality: 'high' });
    const scale = Math.min(1, 1200 / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    canvas.getContext('2d').drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    return await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.82));
  } catch (e) {
    return await new Promise((resolve, reject) => {
      const img = new Image();
      const timer = setTimeout(() => reject(new Error('写真の読み込みに時間がかかっています')), 15000);
      img.onerror = () => { clearTimeout(timer); reject(new Error('この写真は読み込めませんでした')); };
      img.onload = () => {
        clearTimeout(timer);
        const scale = Math.min(1, 1200 / Math.max(img.width, img.height));
        const canvas = document.createElement('canvas');
        canvas.width = Math.round(img.width * scale);
        canvas.height = Math.round(img.height * scale);
        canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
        canvas.toBlob(resolve, 'image/jpeg', 0.82);
      };
      img.src = URL.createObjectURL(file);
    });
  }
}

// 入力欄の要素を取ってくる
const composer = document.getElementById('composer');
const composerInput = document.getElementById('composer-input');
const composerPhoto = document.getElementById('composer-photo');
const composerPhotoName = document.getElementById('composer-photo-name');
composerPhoto.addEventListener('change', () => {
  composerPhotoName.textContent = '';
  const preview = document.getElementById('composer-preview');
  const wrap = document.getElementById('composer-preview-wrap');
  if (composerPhoto.files[0]) { preview.src = URL.createObjectURL(composerPhoto.files[0]); wrap.hidden = false; }
  else wrap.hidden = true;
  updateComposerState();
});

// ボタンが押されたら入力欄を開く
// addEventListener は「この出来事が起きたら、この関数を呼んで」という予約
document.getElementById('pin-button').addEventListener('click', () => {
  if (!currentUser) {
    statusEl.textContent = 'ピンを置くにはログインが必要です';
    return;
  }
  if (myLat === null) {
    statusEl.textContent = '現在地がまだ取れていません';
    return;
  }
  document.getElementById('location-confirm').hidden = false;
  document.body.classList.add('locating');
  if (window.__adjustMarker) map.removeLayer(window.__adjustMarker);
  if (window.__adjustCircle) map.removeLayer(window.__adjustCircle);
  window.__adjustCircle = L.circle([myLat, myLng], { radius: 100, color: '#475569', dashArray: '6 6', weight: 1.5, fillColor: '#63b3ed', fillOpacity: 0.18 }).addTo(map);
  window.__adjustMarker = L.marker([myLat, myLng], { draggable: true, icon: L.divIcon({ className: '', html: '<div class="post-point"></div>', iconSize: [0,0], iconAnchor: [0,0] }) }).addTo(map);
  map.fitBounds(window.__adjustCircle.getBounds(), { padding: [40, 40] });
  window.__mapTapHandler = (e) => {
    if (map.distance([myLat, myLng], e.latlng) <= 100) window.__adjustMarker.setLatLng(e.latlng);
    else statusEl.textContent = '青い円の中をタップしてね';
  };
  map.on('click', window.__mapTapHandler);
  window.__adjustMarker.on('dragend', () => {
    const pos = window.__adjustMarker.getLatLng();
    const dist = map.distance([myLat, myLng], pos);
    if (dist > 100) {
      const ratio = 100 / dist;
      window.__adjustMarker.setLatLng([
        myLat + (pos.lat - myLat) * ratio,
        myLng + (pos.lng - myLng) * ratio
      ]);
      statusEl.textContent = '微調整は100m以内までです';
    }
  });
});

// 入力欄を閉じてキーボードも下げる
function closeComposer() {
  if (window.__adjustMarker) { map.removeLayer(window.__adjustMarker); window.__adjustMarker = null; }
  composer.hidden = true;
  document.body.classList.remove('composing');
  composerInput.value = '';
  composerPhoto.value = '';
  composerPhotoName.textContent = '';
  composerInput.blur();
}

// 「置く」が押されたら現在地にピンを置く
// まだ保存していないので、再読み込みすると消える
document.getElementById('composer-post').addEventListener('click', async () => {
  const text = composerInput.value.trim();
  const photoFile = composerPhoto.files[0];
  if (!text && !photoFile) return;
  if (!currentUser) {
    statusEl.textContent = 'ピンを置くにはログインが必要です';
    return;
  }

  let photoPath = null;
  if (photoFile) {
    statusEl.textContent = '写真をアップロードしています…';
    let blob;
    try { blob = await shrinkPhoto(photoFile); }
    catch (e) { statusEl.textContent = e.message; return; }
    if (!blob) { statusEl.textContent = '写真の変換に失敗しました'; return; }
    photoPath = currentUser.id + '/' + crypto.randomUUID() + '.jpg';
    const { error: upError } = await supabaseClient.storage
      .from('pin-photos').upload(photoPath, blob, { contentType: 'image/jpeg' });
    if (upError) {
      statusEl.textContent = '写真のアップロードに失敗しました: ' + upError.message;
      return;
    }
  }
  const { error } = await supabaseClient
    .from('pins')
    .insert({ body: text,
      lat: window.__adjustMarker ? window.__adjustMarker.getLatLng().lat : myLat,
      lng: window.__adjustMarker ? window.__adjustMarker.getLatLng().lng : myLng,
      user_id: currentUser.id, photo_path: photoPath });

  if (error) {
    statusEl.textContent = 'ピンの保存に失敗しました: ' + error.message;
    return;
  }

  loadPins();
  statusEl.textContent = 'ピンを保存しました';
  closeComposer();
});

// 「やめる」が押されたら閉じるだけ
document.getElementById('composer-cancel').addEventListener('click', closeComposer);

// 開発用：現在地の代わりに駒場の座標を使う
// 自宅の正確な位置をテスト投稿しないための安全策

// ---- ログイン（メールにリンクを送る方式。パスワード不要） ----
let currentUser = null;
const authStatus = document.getElementById('auth-status');
const authGoogleBtn = document.getElementById('auth-google');
const authLogoutBtn = document.getElementById('auth-logout');

// ログイン状態に合わせて表示を切り替える
function renderAuth() {
  document.getElementById('friends-box').hidden = !currentUser || !document.querySelector('#bottom-nav button[data-page="friends"]').classList.contains('active');
  loadPins();
  if (currentUser) {
    ensureProfile();
    loadFriends();
    checkInviteParam();
  }
  if (currentUser) {
    authStatus.textContent = currentUser.email;
    authGoogleBtn.hidden = true;
    authLogoutBtn.hidden = false;
    document.getElementById('account-button').hidden = false;
  } else {
    authStatus.textContent = '未ログイン';
    authGoogleBtn.hidden = false;
    authLogoutBtn.hidden = true;
    document.getElementById('account-button').hidden = true;
    document.getElementById('account-panel').hidden = true;
  }
}

// ページを開いた時点でログイン済みか確認する
supabaseClient.auth.getSession().then(({ data }) => {
  currentUser = data.session ? data.session.user : null;
  renderAuth();
});

// ログイン・ログアウトの変化を監視する
supabaseClient.auth.onAuthStateChange((event, session) => {
  currentUser = session ? session.user : null;
  renderAuth();
});

// ログアウト
authLogoutBtn.addEventListener('click', async () => {
  await supabaseClient.auth.signOut();
});

// ---- プロフィール（表示名） ----
let profileChecked = false;
async function ensureProfile() {
  if (profileChecked) return;
  profileChecked = true;
  const { data } = await supabaseClient
    .from('profiles').select('*').eq('id', currentUser.id).maybeSingle();
  if (!data) {
    document.getElementById('profile-box').hidden = false;
    document.getElementById('profile-name').focus();
  }
}

document.getElementById('profile-save').addEventListener('click', async () => {
  const name = document.getElementById('profile-name').value.trim();
  if (!name) return;
  const { error } = await supabaseClient.from('profiles')
    .insert({ id: currentUser.id, display_name: name });
  if (!error) {
    document.getElementById('profile-box').hidden = true;
    statusEl.textContent = '表示名を保存しました';
    loadFriends();
  }
});

// ---- 友達リスト ----
async function loadFriends() {
  const listEl = document.getElementById('friends-list');
  const { data: friendships, error } = await supabaseClient
    .from('friendships').select('*').eq('status', 'accepted');
  if (error || !friendships || friendships.length === 0) {
    listEl.textContent = 'まだ友達がいません';
    return;
  }
  const friendIds = friendships.map(f =>
    f.requester_id === currentUser.id ? f.addressee_id : f.requester_id);
  const { data: profiles } = await supabaseClient
    .from('profiles').select('*').in('id', friendIds);
  const { data: pins } = await supabaseClient.from('pins').select('id,user_id').gt('expires_at', new Date().toISOString());
  listEl.innerHTML = '';
  const allBtn = document.createElement('button');
  allBtn.className = 'friend-row' + (!window.__friendFilter ? ' active' : '');
  allBtn.textContent = 'みんなの投稿';
  allBtn.addEventListener('click', () => { window.__friendFilter = null; loadPins(); loadFriends(); switchToMap(); });
  listEl.appendChild(allBtn);
  for (const p of (profiles || [])) {
    const unseen = (pins || []).some(pin => pin.user_id === p.id && !seenPins.has(pin.id));
    const btn = document.createElement('button');
    btn.className = 'friend-row' + (unseen ? ' glow' : '') + (window.__friendFilter === p.id ? ' active' : '');
    btn.textContent = p.display_name;
    btn.addEventListener('click', () => {
      window.__friendFilter = p.id;
      (pins || []).filter(pin => pin.user_id === p.id).forEach(pin => markSeen(pin.id));
      loadPins(); loadFriends(); switchToMap();
    });
    listEl.appendChild(btn);
  }
}

// ---- 招待リンク ----
document.getElementById('invite-button').addEventListener('click', async () => {
  const { data, error } = await supabaseClient
    .from('invites').insert({ creator_id: currentUser.id })
    .select().single();
  if (error) {
    statusEl.textContent = '招待リンクの作成に失敗しました';
    return;
  }
  const url = window.location.origin + window.location.pathname + '?invite=' + data.token;
  try {
    await navigator.clipboard.writeText(url);
    statusEl.textContent = '招待リンクをコピーしました';
  } catch (e) {
    statusEl.textContent = '招待リンク: ' + url;
  }
});

function checkInviteParam() {
  const token = new URLSearchParams(window.location.search).get('invite');
  if (token) document.getElementById('invite-banner').hidden = false;
}

document.getElementById('invite-accept').addEventListener('click', async () => {
  const token = new URLSearchParams(window.location.search).get('invite');
  const { error } = await supabaseClient.rpc('accept_invite', { invite_token: token });
  document.getElementById('invite-banner').hidden = true;
  history.replaceState(null, '', window.location.pathname);
  if (error) {
    statusEl.textContent = '招待の受け取りに失敗しました';
    return;
  }
  statusEl.textContent = '繋がりました';
  loadFriends();
  loadPins();
});

document.getElementById('invite-decline').addEventListener('click', () => {
  document.getElementById('invite-banner').hidden = true;
  history.replaceState(null, '', window.location.pathname);
});

// Googleでログイン（メール送信制限を受けない）
authGoogleBtn.addEventListener('click', async () => {
  const { error } = await supabaseClient.auth.signInWithOAuth({
    provider: 'google',
    options: { redirectTo: window.location.origin + window.location.pathname }
  });
  if (error) statusEl.textContent = 'Googleログインに失敗しました: ' + error.message;
});

// ---- アカウント管理 ----
let myProfile = null;
async function signedAvatarUrl(path) {
  if (!path) return '';
  const { data } = await supabaseClient.storage.from('avatars').createSignedUrl(path, 3600);
  return data ? data.signedUrl : '';
}
async function openAccount() {
  const panel = document.getElementById('account-panel');
  panel.hidden = false;
  document.getElementById('account-email').textContent = currentUser.email;
  const { data } = await supabaseClient.from('profiles').select('*').eq('id', currentUser.id).maybeSingle();
  myProfile = data;
  document.getElementById('account-name').textContent = data ? data.display_name : '未設定';
  document.getElementById('account-name-input').value = data ? data.display_name : '';
  document.getElementById('account-avatar').src = await signedAvatarUrl(data && data.avatar_path);
  renderAccountFriends();
}
async function renderAccountFriends() {
  const box = document.getElementById('account-friends');
  box.textContent = '';
  const { data: friendships } = await supabaseClient.from('friendships').select('*').eq('status', 'accepted');
  if (!friendships || !friendships.length) { box.textContent = 'まだ友達がいません'; return; }
  const ids = friendships.map(f => f.requester_id === currentUser.id ? f.addressee_id : f.requester_id);
  const { data: profiles } = await supabaseClient.from('profiles').select('*').in('id', ids);
  for (const f of friendships) {
    const fid = f.requester_id === currentUser.id ? f.addressee_id : f.requester_id;
    const p = (profiles || []).find(x => x.id === fid);
    const row = document.createElement('div'); row.className = 'account-friend';
    const img = document.createElement('img'); img.src = await signedAvatarUrl(p && p.avatar_path);
    const name = document.createElement('span'); name.textContent = p ? p.display_name : '名前未設定';
    const btn = document.createElement('button'); btn.textContent = '解除';
    btn.addEventListener('click', async () => {
      if (!confirm(name.textContent + ' との接続を切りますか？')) return;
      await supabaseClient.from('friendships').delete()
        .or('and(requester_id.eq.' + f.requester_id + ',addressee_id.eq.' + f.addressee_id + ')');
      renderAccountFriends(); loadFriends(); loadPins();
    });
    row.append(img, name, btn); box.appendChild(row);
  }
}
document.getElementById('account-button').addEventListener('click', openAccount);
document.getElementById('account-close').addEventListener('click', () => {
  document.getElementById('account-panel').hidden = true;
});
document.getElementById('account-save').addEventListener('click', async () => {
  const name = document.getElementById('account-name-input').value.trim();
  if (!name) return;
  let avatarPath = myProfile ? myProfile.avatar_path : null;
  const file = document.getElementById('account-avatar-input').files[0];
  if (file) {
    let blob;
    try { blob = await shrinkPhoto(file); }
    catch (e) { statusEl.textContent = e.message; return; }
    avatarPath = currentUser.id + '/avatar-' + Date.now() + '.jpg';
    const { error } = await supabaseClient.storage.from('avatars')
      .upload(avatarPath, blob, { contentType: 'image/jpeg', upsert: true });
    if (error) { statusEl.textContent = 'アイコンの保存に失敗しました: ' + error.message; return; }
  }
  const { error } = await supabaseClient.from('profiles')
    .upsert({ id: currentUser.id, display_name: name, avatar_path: avatarPath });
  if (error) { statusEl.textContent = '保存に失敗しました: ' + error.message; return; }
  statusEl.textContent = 'アカウントを保存しました';
  document.getElementById('account-avatar-input').value = '';
  openAccount(); loadFriends(); loadPins();
});

// 下のナビでページ切り替え
document.querySelectorAll('#bottom-nav button').forEach(btn => {
  btn.addEventListener('click', () => {
    document.querySelectorAll('#bottom-nav button').forEach(b => b.classList.toggle('active', b === btn));
    const page = btn.dataset.page;
    document.getElementById('friends-box').hidden = page !== 'friends' || !currentUser;
    const panel = document.getElementById('account-panel');
    if (page === 'account' && currentUser) {
      panel.hidden = false;
      document.getElementById('account-button').click();
    } else {
      panel.hidden = true;
    }
    if (page !== 'map' && !currentUser) statusEl.textContent = 'ログインすると使えます';
  });
});

// アイコンを選んだら保存前にプレビュー
document.getElementById('account-avatar-input').addEventListener('change', (e) => {
  const file = e.target.files[0];
  if (file) document.getElementById('account-avatar').src = URL.createObjectURL(file);
});

document.getElementById('location-next').addEventListener('click', () => {
  if (window.__adjustCircle) { map.removeLayer(window.__adjustCircle); window.__adjustCircle = null; }
  if (window.__mapTapHandler) { map.off('click', window.__mapTapHandler); window.__mapTapHandler = null; }
  document.getElementById('location-confirm').hidden = true;
  document.body.classList.remove('locating');
  composer.hidden = false;
  document.body.classList.add('composing');
  composerInput.focus();
});
document.getElementById('location-cancel').addEventListener('click', () => {
  document.getElementById('location-confirm').hidden = true;
  document.body.classList.remove('locating');
  if (window.__adjustMarker) { map.removeLayer(window.__adjustMarker); window.__adjustMarker = null; }
  if (window.__adjustCircle) { map.removeLayer(window.__adjustCircle); window.__adjustCircle = null; }
  if (window.__mapTapHandler) { map.off('click', window.__mapTapHandler); window.__mapTapHandler = null; }
});

function switchToMap() {
  document.querySelector('#bottom-nav button[data-page="map"]').click();
}

document.getElementById('account-avatar').addEventListener('click', () => {
  document.getElementById('account-avatar-input').click();
});

function updateComposerState() {
  const count = document.getElementById('composer-count');
  if (count) count.textContent = composerInput.value.length + '/200';
  document.getElementById('composer-post').disabled = !composerInput.value.trim() && !composerPhoto.files[0];
}
composerInput.addEventListener('input', () => {
  composerInput.style.height = 'auto';
  composerInput.style.height = composerInput.scrollHeight + 'px';
  updateComposerState();
});
document.getElementById('composer-preview-remove').addEventListener('click', () => {
  composerPhoto.value = '';
  document.getElementById('composer-preview-wrap').hidden = true;
  updateComposerState();
});
updateComposerState();
