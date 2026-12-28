'use strict';
// 間取り図タスク MVP: 場所マーカー + 場所別タスク。保存は localStorage のみ（サーバー送信なし）。
const KEY = 'floorplan-tasks-v1';
const PILLARS = { '19': '第19柱 家事', '99': '第99柱 断捨離', '100': '第100柱 掃除' };

function seed() {
  return {
    bg: '',
    places: [
      { id: 'p1', name: '流し', x: 14, y: 16, tasks: [{ id: 't1', title: '洗い物', pillar: '19', done: false }] },
      { id: 'p2', name: '洗面所', x: 12, y: 42, tasks: [{ id: 't2', title: '洗面台を拭く', pillar: '100', done: false }] },
      { id: 'p3', name: '玄関', x: 14, y: 64, tasks: [{ id: 't3', title: '不明な荷物を当日処分', pillar: '99', done: false }] },
      { id: 'p4', name: '床', x: 68, y: 58, tasks: [{ id: 't4', title: 'Floor Zero（床置きゼロ）', pillar: '99', done: false }] },
    ],
  };
}
let state;
try { state = JSON.parse(localStorage.getItem(KEY)) || seed(); } catch (e) { state = seed(); }
let gridEdit=false;
let selectedId = state.places[0] ? state.places[0].id : null;
const $ = (id) => document.getElementById(id);
const plan = $('plan');

function save() { try { localStorage.setItem(KEY, JSON.stringify(state)); } catch (e) { /* 容量超過時は保存を諦める */ } }
function uid() { return 'x' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7); }
function selected() { return state.places.find((p) => p.id === selectedId) || null; }

function render() {
  $('bgImg').hidden = !state.bg;
  $('defaultPlan').style.display = state.bg ? 'none' : '';
  if (state.bg) $('bgImg').src = state.bg;
  renderGrid();
  const box = $('markers'); box.innerHTML = '';
  let total = 0, done = 0;
  for (const p of state.places) {
    const open = p.tasks.filter((t) => !t.done).length;
    total += p.tasks.length; done += p.tasks.length - open;
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'marker' + (p.id === selectedId ? ' selected' : '') + (p.tasks.length && !open ? ' done-all' : '');
    b.style.left = p.x + '%'; b.style.top = p.y + '%';
    b.textContent = '📍' + p.name;
    if (open) { const s = document.createElement('span'); s.className = 'badge'; s.textContent = open; b.appendChild(s); }
    b.addEventListener('pointerdown', (ev) => startDrag(ev, p));
    box.appendChild(b);
  }
  $('progress').textContent = total ? `タスク ${done} / ${total} 完了` + (done === total ? '。全部終わりました。' : `。残り ${total - done} 件。`) : 'タスクはまだありません。';
  const p = selected();
  $('placeTitle').textContent = p ? p.name : '場所を選んでください';
  $('placeEdit').hidden = !p; $('taskForm').hidden = !p;
  if (p) $('placeName').value = p.name;
  const tl = $('taskList'); tl.innerHTML = '';
  if (p) for (const t of p.tasks) {
    const li = document.createElement('li'); if (t.done) li.className = 'done';
    const cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = t.done;
    cb.setAttribute('aria-label', t.title + ' を完了にする');
    cb.addEventListener('change', () => { t.done = cb.checked; save(); render(); });
    const span = document.createElement('span'); span.textContent = t.title;
    li.append(cb, span);
    if (PILLARS[t.pillar]) { const tag = document.createElement('span'); tag.className = 'pillar'; tag.textContent = PILLARS[t.pillar]; li.appendChild(tag); }
    const del = document.createElement('button'); del.type = 'button'; del.className = 'del'; del.textContent = '削除';
    del.addEventListener('click', () => { p.tasks = p.tasks.filter((x) => x.id !== t.id); save(); render(); });
    li.appendChild(del); tl.appendChild(li);
  }
  const pl = $('placeList'); pl.innerHTML = '';
  for (const q of state.places) {
    const li = document.createElement('li');
    const b = document.createElement('button'); b.type = 'button';
    const open = q.tasks.filter((t) => !t.done).length;
    b.textContent = `${q.name}（残り ${open} / 全 ${q.tasks.length}）`;
    b.addEventListener('click', () => { selectedId = q.id; render(); });
    li.appendChild(b); pl.appendChild(li);
  }
}

function gridDims(){ const cols=parseInt($('gridSize').value,10)||0; return {cols, rows: cols? Math.round(cols*3/4):0}; }
function renderGrid(){
  const g=$('grid'); g.innerHTML='';
  const {cols,rows}=gridDims();
  g.style.display=cols?'grid':'none';
  if(!cols) return;
  g.style.gridTemplateColumns=`repeat(${cols},1fr)`;
  g.style.gridTemplateRows=`repeat(${rows},1fr)`;
  for(let r=0;r<rows;r++) for(let c=0;c<cols;c++){
    const cell=document.createElement('button'); cell.type='button'; cell.className='cell';
    cell.setAttribute('aria-label',`セル ${c+1}-${r+1}`);
    if(state.places.some(p=>p.cell&&p.cell.c===c&&p.cell.r===r)) cell.classList.add('has-place');
    cell.addEventListener('click',(ev)=>{
      ev.stopPropagation();
      if(!gridEdit) return;
      let p=state.places.find(q=>q.cell&&q.cell.c===c&&q.cell.r===r);
      if(!p){ p={id:uid(),name:'新しい場所',x:(c+.5)/cols*100,y:(r+.5)/rows*100,cell:{c,r},tasks:[]}; state.places.push(p); }
      selectedId=p.id; save(); render(); $('placeName').focus(); $('placeName').select();
    });
    g.appendChild(cell);
  }
}
$('gridSize').addEventListener('change',render);
$('gridMode').addEventListener('click',()=>{
  gridEdit=!gridEdit;
  $('gridMode').textContent='セルで場所を定義: '+(gridEdit?'ON':'OFF');
  $('gridMode').setAttribute('aria-pressed',String(gridEdit));
});
function planPos(ev) {
  const r = plan.getBoundingClientRect();
  return { x: Math.min(98, Math.max(2, (ev.clientX - r.left) / r.width * 100)),
           y: Math.min(98, Math.max(4, (ev.clientY - r.top) / r.height * 100)) };
}
let drag = null;
function startDrag(ev, p) {
  ev.preventDefault(); ev.stopPropagation();
  selectedId = p.id; drag = { p, moved: false };
  const move = (e) => { const pos = planPos(e); p.x = pos.x; p.y = pos.y; drag.moved = true; render(); };
  const up = () => { removeEventListener('pointermove', move); removeEventListener('pointerup', up); if (drag.moved) save(); drag = null; render(); };
  addEventListener('pointermove', move); addEventListener('pointerup', up);
  render();
}
plan.addEventListener('click', (ev) => {
  if (gridEdit || ev.target.closest('.marker')) return;
  const pos = planPos(ev);
  const p = { id: uid(), name: '新しい場所', x: pos.x, y: pos.y, tasks: [] };
  state.places.push(p); selectedId = p.id; save(); render();
  $('placeName').focus(); $('placeName').select();
});
$('placeName').addEventListener('input', () => { const p = selected(); if (p) { p.name = $('placeName').value || '場所'; save(); render(); $('placeName').focus(); } });
$('deletePlace').addEventListener('click', () => {
  const p = selected(); if (!p) return;
  state.places = state.places.filter((x) => x.id !== p.id);
  selectedId = state.places[0] ? state.places[0].id : null; save(); render();
});
$('taskForm').addEventListener('submit', (ev) => {
  ev.preventDefault(); const p = selected(); if (!p) return;
  const title = $('taskTitle').value.trim(); if (!title) return;
  p.tasks.push({ id: uid(), title, pillar: $('taskPillar').value, done: false });
  $('taskTitle').value = ''; save(); render();
});

// 下絵: 画像アップロード / 動画フレーム抽出（端末内処理、縮小して保存）
function setBgFromSource(src, w, h) {
  const scale = Math.min(1, 1280 / Math.max(w, h));
  const c = document.createElement('canvas');
  c.width = Math.round(w * scale); c.height = Math.round(h * scale);
  c.getContext('2d').drawImage(src, 0, 0, c.width, c.height);
  state.bg = c.toDataURL('image/jpeg', 0.8); save(); render();
}
$('imgInput').addEventListener('change', () => {
  const f = $('imgInput').files[0]; if (!f) return;
  const img = new Image();
  img.onload = () => { setBgFromSource(img, img.naturalWidth, img.naturalHeight); URL.revokeObjectURL(img.src); };
  img.src = URL.createObjectURL(f);
});
const video = $('video');
$('videoInput').addEventListener('change', () => {
  const f = $('videoInput').files[0]; if (!f) return;
  video.src = URL.createObjectURL(f); video.hidden = false; $('videoCtl').hidden = false;
  video.addEventListener('loadedmetadata', () => { video.currentTime = video.duration * 0.1; }, { once: true });
});
$('videoSeek').addEventListener('input', () => { if (video.duration) video.currentTime = video.duration * $('videoSeek').value / 100; });
$('grabFrame').addEventListener('click', () => {
  if (!video.videoWidth) return;
  setBgFromSource(video, video.videoWidth, video.videoHeight);
  video.hidden = true; $('videoCtl').hidden = true;
});
$('clearBg').addEventListener('click', () => { state.bg = ''; save(); render(); });

$('exportBtn').addEventListener('click', () => {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([JSON.stringify(state, null, 2)], { type: 'application/json' }));
  a.download = 'floorplan-tasks.json'; a.click(); URL.revokeObjectURL(a.href);
});
$('importInput').addEventListener('change', async () => {
  const f = $('importInput').files[0]; if (!f) return;
  try {
    const data = JSON.parse(await f.text());
    if (!Array.isArray(data.places)) throw new Error('形式が違います');
    state = { bg: typeof data.bg === 'string' ? data.bg : '', places: data.places };
    selectedId = state.places[0] ? state.places[0].id : null; save(); render();
  } catch (e) { $('progress').textContent = '読み込みに失敗しました: ' + e.message; }
});
render();
