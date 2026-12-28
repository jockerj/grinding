/* annotate.js — 목업 공용 메모 레이어 (나-목업-클로드)
 * 규칙: 이 파일은 클로드가 유지보수한다. 사장님은 목업 위에서 더블클릭(또는 Alt+클릭)으로 메모만 얹는다.
 * 저장: 브라우저 localStorage(즉시 버퍼) + 실제 파일 _notes.json(File System Access API) — 클로드가 Read로 읽는 원본.
 * 형식: _notes.json = { "003":[ {key,sel,label,tag,text,tags,done,ts}, ... ], "130":[...] }
 * 확장: 지금은 text만. 나중에 tags/done을 체크박스로 승격해도 같은 파일 구조 그대로.
 */
(function () {
  "use strict";
  if (window.__mtnLoaded) return; window.__mtnLoaded = true;

  var FILE_NAME = "_notes.json";
  // 위치 규약: _notes.json 은 index.html 이 있는 목업 폴더에 둔다.
  // 정체는 위치가 정한다. 페이지가 놓인 폴더 경로가 이 프로젝트 목업의 유일한 식별자다.
  // 프로젝트 이름은 겹칠 수 있어도 디스크의 폴더 경로는 겹치지 않으므로,
  // 저장 키와 파일 핸들 키를 전부 이 경로로 갈라 프로젝트 간 간섭을 구조적으로 막는다.
  // (제23판은 PROJECT.name 으로 갈랐으나 파일 핸들이 공용 키로 남아 프로젝트가 서로 붙었다.)
  var FOLDER = (function () {
    var p = location.pathname || "";
    try { p = decodeURIComponent(p); } catch (e) {}
    return p.replace(/[^/\\]*$/, "");
  })();
  var LS_KEY = "mockup_notes:" + FOLDER;

  /* ---------- 페이지 id (파일명에서) ---------- */
  function pageId() {
    var p = (location.pathname || "").split("/").pop() || "";
    p = p.replace(/\.html?$/i, "");
    if (!p) { var m = (document.title || "").match(/^\s*([0-9a-z]+)/i); p = m ? m[1] : "page"; }
    return p;
  }
  var PAGE = pageId();

  /* ---------- 요소 식별 ---------- */
  function cssPath(el) {
    if (el.dataset && el.dataset.nid) return '[data-nid="' + el.dataset.nid + '"]';
    var parts = [];
    while (el && el.nodeType === 1 && el !== document.body) {
      if (el.id) { parts.unshift("#" + cssEsc(el.id)); break; }
      var tag = el.tagName.toLowerCase();
      var parent = el.parentNode;
      if (parent && parent.children) {
        var sibs = [], i;
        for (i = 0; i < parent.children.length; i++) if (parent.children[i].tagName === el.tagName) sibs.push(parent.children[i]);
        if (sibs.length > 1) tag += ":nth-of-type(" + (sibs.indexOf(el) + 1) + ")";
      }
      parts.unshift(tag);
      el = el.parentNode;
    }
    return parts.join(">");
  }
  function cssEsc(s) { return (window.CSS && CSS.escape) ? CSS.escape(s) : s.replace(/[^\w-]/g, "\\$&"); }
  function keyOf(el) { return el.dataset && el.dataset.nid ? "nid:" + el.dataset.nid : "sel:" + cssPath(el); }
  function labelOf(el) {
    var t = (el.textContent || "").replace(/\s+/g, " ").trim();
    if (t.length > 34) t = t.slice(0, 34) + "…";
    var cls = el.className && typeof el.className === "string" ? "." + el.className.trim().split(/\s+/)[0] : "";
    return el.tagName.toLowerCase() + cls + (t ? " · “" + t + "”" : "");
  }

  /* ---------- UI 상태(패널 열림/모드) — 화면 전환에도 계속 플로팅 ---------- */
  var UI_KEY = "mockup_notes_ui:" + FOLDER;
  var ui = { open: false, mode: "all", showDone: false, scroll: 0 };   // 목록 기본값 = 전체 · 해소는 숨김(버튼으로 펼침)
  function loadUI() { try { var u = JSON.parse(localStorage.getItem(UI_KEY) || "{}"); if (u && typeof u === "object") { ui.open = !!u.open; ui.showDone = !!u.showDone; ui.scroll = u.scroll || 0; } } catch (e) {} ui.mode = "all"; }  // 열림·해소표시·스크롤 위치는 기억, 모드는 항상 전체로 시작
  function saveUI() { try { localStorage.setItem(UI_KEY, JSON.stringify(ui)); } catch (e) {} }

  /* ---------- 저장소 ---------- */
  var store = {};        // 전체 { pageId: [notes] }
  function loadLS() { try { store = JSON.parse(localStorage.getItem(LS_KEY) || "{}"); } catch (e) { store = {}; } if (!store || typeof store !== "object") store = {}; sanitize(store); }  // 켤 때마다 소독 — localStorage에 남은 미래 도장 제거
  function saveLS() { try { localStorage.setItem(LS_KEY, JSON.stringify(store)); } catch (e) {} }
  function notes() { return store[PAGE] || (store[PAGE] = []); }
  function findNote(key) { var a = notes(), i; for (i = 0; i < a.length; i++) if (a[i].key === key) return a[i]; return null; }
  function nowTs() {  // 한국시간(Asia/Seoul) — 병합 우선순위 판정에 쓰이므로 실제 시계와 같아야 한다
    try {
      var parts = {};
      new Intl.DateTimeFormat('sv-SE', {timeZone:'Asia/Seoul',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(new Date()).forEach(function(p) { parts[p.type] = p.value; });
      return parts.year + '-' + parts.month + '-' + parts.day + ' ' + parts.hour + ':' + parts.minute;
    } catch (e) { return ""; }
  }

  function upsert(el, text) {
    var key = keyOf(el), a = notes(), n = findNote(key);
    text = (text || "").trim();
    if (!text) { if (n) { a.splice(a.indexOf(n), 1); } }
    else if (n) { if (n.text !== text) { delete n.res; delete n.resTs; n.done = false; n.doneTs = nowTs(); } n.text = text; n.ts = nowTs(); n.label = labelOf(el); n.sel = cssPath(el); }  // 내용을 고치면 다시 이슈로(재요구)
    else { a.push({ key: key, sel: cssPath(el), label: labelOf(el), tag: el.tagName.toLowerCase(), text: text, tags: [], done: false, ts: nowTs() }); }
    saveLS(); persist(); render();
  }

  /* ---------- 파일(File System Access) ---------- */
  var fileHandle = null, canFS = !!window.showSaveFilePicker, saveTimer = null;

  // 최소 IndexedDB (핸들 보관 → 새로고침에도 재연결)
  function idb(cb) {
    var r = indexedDB.open("mtn", 1);
    r.onupgradeneeded = function () { r.result.createObjectStore("kv"); };
    r.onsuccess = function () { cb(r.result); };
    r.onerror = function () { cb(null); };
  }
  function idbSet(k, v) { idb(function (db) { if (!db) return; try { db.transaction("kv", "readwrite").objectStore("kv").put(v, k); } catch (e) {} }); }
  function idbGet(k, cb) { idb(function (db) { if (!db) return cb(null); try { var g = db.transaction("kv", "readonly").objectStore("kv").get(k); g.onsuccess = function () { cb(g.result || null); }; g.onerror = function () { cb(null); }; } catch (e) { cb(null); } }); }

  // 미래 시각 소독 — 시계 오류·과거 버그로 남은 미래 도장은 지금으로 끌어내린다(이게 남으면 확인이 영원히 진다)
  function sanitize(obj) {
    var now = nowTs();
    Object.keys(obj || {}).forEach(function (pg) {
      (obj[pg] || []).forEach(function (m) {
        ["ts", "doneTs", "resTs"].forEach(function (f) { if (m[f] && m[f] > now) m[f] = now; });
      });
    });
    return obj;
  }

  function mergeInto(base, incoming) {
    // 필드별 병합 — 메모 내용(ts)·확인 상태(doneTs)·클로드 답글(resTs)을 따로 최신 우선.
    // 통째 비교를 버린 이유: 답글만 단 판이 확인을 덮거나, 확인이 답글을 지우는 교차 오염 방지.
    sanitize(base); sanitize(incoming);
    Object.keys(incoming || {}).forEach(function (pg) {
      var into = base[pg] || (base[pg] = []);
      (incoming[pg] || []).forEach(function (nf) {
        var ex = null, i; for (i = 0; i < into.length; i++) if (into[i].key === nf.key) { ex = into[i]; break; }
        if (!ex) { into.push(nf); return; }
        var m = {}; var newerBody = ((nf.ts || "") > (ex.ts || "")) ? nf : ex;
        ["key", "sel", "label", "tag", "text", "tags", "ts"].forEach(function (f) { if (newerBody[f] !== undefined) m[f] = newerBody[f]; });
        var doneSide = ((nf.doneTs || "") > (ex.doneTs || "")) ? nf : ex;
        m.done = !!doneSide.done; if (doneSide.doneTs) m.doneTs = doneSide.doneTs;
        var resSide = ((nf.resTs || "") > (ex.resTs || "")) ? nf : ex;
        if (resSide.res !== undefined) m.res = resSide.res; if (resSide.resTs) m.resTs = resSide.resTs;
        into[into.indexOf(ex)] = m;
      });
    });
    return base;
  }

  // 읽기에 실패하면 절대 쓰지 않는다. 예전에는 실패를 조용히 삼키고 store 를 그대로
  // 파일에 썼는데, 빈 store(새 브라우저)나 남의 프로젝트 store 가 파일을 덮어 메모를 잃었다.
  // 참을 돌려주면 읽은 것이고 거짓이면 읽지 못한 것이다. 부르는 쪽이 그때 멈춘다.
  async function readFileToStore() {
    if (!fileHandle) return false;
    try {
      var f = await fileHandle.getFile();
      var txt = await f.text();
      if (txt && txt.indexOf("\uFFFD") >= 0) throw new Error("파일이 UTF-8이 아니다");
      var obj = txt ? JSON.parse(txt) : {};
      store = mergeInto(store, obj);
      saveLS();
      return true;
    } catch (e) { lastReadErr = e && e.message ? e.message : "읽지 못했다"; return false; }
  }
  var lastReadErr = "";
  async function writeFile() {
    if (!fileHandle) return false;
    try {
      // 쓰기 전에 파일을 다시 읽어 병합 — 클로드가 그새 단 답글(res)을 덮어쓰지 않게.
      // 읽지 못했으면 쓰지 않는다. 덮어쓰면 못 읽은 그 내용을 영영 잃기 때문이다.
      if (!(await readFileToStore())) {
        alert("메모 파일을 읽지 못해 저장하지 않았습니다. " + lastReadErr + "\n\n파일이 UTF-8인지 확인하고 [연결]을 다시 눌러 주세요. 덮어쓰면 파일에 있던 메모를 잃습니다.");
        return false;
      }
      var w = await fileHandle.createWritable();
      await w.write(JSON.stringify(store, null, 2));
      await w.close();
      return true;
    } catch (e) { return false; }
  }
  function persist() {
    if (!fileHandle) return;
    clearTimeout(saveTimer);
    saveTimer = setTimeout(function () { writeFile().then(function (ok) { setStatus(ok ? "saved" : "err"); }); }, 350);
  }

  async function ensurePerm(handle, prompt) {
    if (!handle.queryPermission) return true;
    var opt = { mode: "readwrite" };
    if ((await handle.queryPermission(opt)) === "granted") return true;
    if (prompt && (await handle.requestPermission(opt)) === "granted") return true;
    return false;
  }

  async function connectFile() {
    if (!canFS) { alert("이 브라우저는 파일 자동저장을 지원하지 않아요.\n하단 [내보내기]로 _notes.json을 저장해 주세요."); return; }
    try {
      fileHandle = await window.showSaveFilePicker({
        suggestedName: FILE_NAME,
        types: [{ description: "메모", accept: { "application/json": [".json"] } }]
      });
      // 위치 규약 강제: 이름이 _notes.json 이 아니면 받지 않는다.
      // (브라우저가 핸들의 전체 경로는 숨기므로 이름으로만 검사할 수 있다.)
      if (fileHandle && fileHandle.name !== FILE_NAME) {
        alert("파일 이름이 " + FILE_NAME + " 이어야 합니다.\nindex.html 이 있는 목업 폴더에 " + FILE_NAME + " 으로 지정해 주세요.");
        fileHandle = null; setStatus("nofile"); return;
      }
      await ensurePerm(fileHandle, true);
      await readFileToStore();          // 기존 파일 내용 흡수(덮어쓰기 아님)
      await writeFile();
      idbSet("fileHandle:" + FOLDER, fileHandle);
      setStatus("saved"); render();
    } catch (e) { /* 취소 */ }
  }

  // 바의 [연결] 버튼:
  //  - 아직 연결 없음 → 파일 고르기
  //  - 연결돼 있고 권한도 살아있음(초록) → "다른 파일로 바꿀까요?" 물어보고 새로 고르기
  //  - 연결은 있으나 권한만 풀림(노랑, 브라우저 재시작 등) → 물어보지 않고 "허용"만(한 클릭)
  async function grantOrPick() {
    if (fileHandle) {
      var perm = fileHandle.queryPermission ? await fileHandle.queryPermission({ mode: "readwrite" }) : "granted";
      if (perm === "granted") {
        if (confirm("이미 파일에 연결돼 있어요.\n다른 파일(위치)로 다시 연결할까요?\n\n지금까지의 메모는 새 파일로 함께 옮겨집니다.")) connectFile();
        return;
      }
      var ok = await ensurePerm(fileHandle, true);   // 권한만 풀린 경우 → 재허용
      if (ok) { await readFileToStore(); await writeFile(); setStatus("saved"); render(); return; }
    }
    connectFile();
  }

  async function tryReconnect() {
    if (!canFS) return;
    idbGet("fileHandle:" + FOLDER, async function (h) {
      if (!h) { setStatus("nofile"); return; }
      fileHandle = h;
      var granted = await ensurePerm(h, false);   // 조용히
      if (granted) { await readFileToStore(); setStatus("saved"); render(); }
      else setStatus("reconnect");                  // 클릭 한 번 필요
    });
  }

  /* ---------- 내보내기/불러오기 (폴백) ---------- */
  function exportFile() {
    var blob = new Blob([JSON.stringify(store, null, 2)], { type: "application/json" });
    var a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = FILE_NAME; a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
  }
  function importFile() {
    var inp = document.createElement("input"); inp.type = "file"; inp.accept = ".json,application/json";
    inp.onchange = function () { var f = inp.files[0]; if (!f) return; var r = new FileReader(); r.onload = function () { try { store = mergeInto(store, JSON.parse(r.result)); saveLS(); persist(); render(); } catch (e) { alert("불러오기 실패: JSON 형식이 아니에요"); } }; r.readAsText(f); };
    inp.click();
  }

  /* ---------- UI ---------- */
  var layer, bar, panel, editor, statusEl, countEl;
  function css() {
    var s = document.createElement("style"); s.textContent = "\
.mtn-ui,.mtn-ui *{box-sizing:border-box;font-family:'Malgun Gothic',system-ui,sans-serif}\
.mtn-layer{position:fixed;inset:0;pointer-events:none;z-index:2147483000}\
.mtn-mark{position:absolute;pointer-events:auto;transform:translate(-50%,-50%);width:20px;height:20px;border-radius:50%;background:#ff4d4f;color:#fff;font-size:11px;font-weight:800;display:flex;align-items:center;justify-content:center;cursor:pointer;box-shadow:0 1px 4px rgba(0,0,0,.35);border:2px solid #fff}\
.mtn-mark.done{background:#8a8f98}\
.mtn-hl{position:absolute;pointer-events:none;border:2px solid #ff4d4f;border-radius:6px;background:rgba(255,77,79,.06)}\
.mtn-bar{position:fixed;left:12px;bottom:12px;z-index:2147483600;display:flex;gap:6px;align-items:center;background:#1f2430;color:#e6e9ef;padding:7px 10px;border-radius:10px;font-size:12px;box-shadow:0 4px 16px rgba(0,0,0,.3)}\
.mtn-bar b{color:#fff}\
.mtn-dot{width:8px;height:8px;border-radius:50%;background:#8a8f98;display:inline-block}\
.mtn-dot.ok{background:#3ad07a}.mtn-dot.warn{background:#ffb020}.mtn-dot.err{background:#ff4d4f}\
.mtn-btn{cursor:pointer;background:#2f3646;border:1px solid #3d465a;color:#e6e9ef;padding:4px 8px;border-radius:7px;font-size:11.5px}\
.mtn-btn:hover{background:#3a4356}\
.mtn-btn.pri{background:#3457ff;border-color:#3457ff;color:#fff}\
.mtn-panel{position:fixed;right:12px;bottom:12px;z-index:2147483600;width:380px;max-height:60vh;overflow:auto;background:#eef1f5;border:1px solid #e2e5ea;border-radius:12px;box-shadow:0 8px 28px rgba(0,0,0,.18);display:none;padding-bottom:6px}\
.mtn-panel.open{display:block}\
.mtn-sticky{position:sticky;top:0;z-index:3;background:#fff}\
.mtn-ph{background:#fff;border-bottom:1px solid #eef0f3;padding:10px 12px;font-size:13px;font-weight:800;display:flex;justify-content:space-between;align-items:center}\
.mtn-item{background:#fff;margin:7px 9px;padding:10px 12px;border:1px solid #dfe4ec;border-left:3px solid #ff4d4f;border-radius:10px;cursor:pointer;box-shadow:0 1px 3px rgba(20,30,45,.06)}\
.mtn-item:hover{background:#f7f9fc;border-color:#c8d2e0}\
.mtn-item .lb{font-size:11px;color:#8a8f98;margin-bottom:3px}\
.mtn-item .tx{font-size:12.5px;color:#222;white-space:pre-wrap;line-height:1.55}\
.mtn-item.orph .lb{color:#ff4d4f}\
.mtn-empty{padding:16px 12px;color:#8a8f98;font-size:12px}\
.mtn-pg{display:inline-block;background:#eef1f6;color:#556;font-weight:800;font-size:10px;padding:1px 5px;border-radius:5px;margin-right:5px;cursor:pointer}\
.mtn-del{float:right;color:#ff4d4f;cursor:pointer;font-weight:800;padding:0 2px 0 8px;font-size:13px}\
.mtn-del:hover{color:#c0392b}\
.mtn-tabs{display:flex;gap:4px;align-items:center}\
.mtn-tab{cursor:pointer;font-size:11px;padding:3px 8px;border-radius:6px;background:#f0f2f5;color:#666;font-weight:700}\
.mtn-tab.on{background:#3457ff;color:#fff}\
.mtn-editor{position:fixed;z-index:2147483601;width:300px;background:#fff;border:1px solid #d7dbe2;border-radius:12px;box-shadow:0 10px 30px rgba(0,0,0,.22);padding:10px;display:none}\
.mtn-editor.open{display:block}\
.mtn-editor .eh{font-size:11px;color:#8a8f98;margin-bottom:6px;line-height:1.4}\
.mtn-editor textarea{width:100%;height:88px;resize:vertical;border:1px solid #d7dbe2;border-radius:8px;padding:8px;font-size:13px;font-family:inherit;outline:none}\
.mtn-editor textarea:focus{border-color:#3457ff}\
.mtn-ef{display:flex;gap:6px;margin-top:8px;justify-content:flex-end}\
.mtn-hint{position:fixed;left:12px;bottom:56px;z-index:2147483500;background:rgba(31,36,48,.92);color:#dfe3ea;font-size:11px;padding:6px 9px;border-radius:8px;max-width:260px;line-height:1.5}\
";
    document.head.appendChild(s);
  }

  function build() {
    css();
    layer = el("div", "mtn-layer mtn-ui"); document.body.appendChild(layer);

    bar = el("div", "mtn-bar mtn-ui");
    statusEl = el("span", "mtn-dot");
    var lab = el("b", ""); lab.textContent = "메모";
    countEl = el("span", ""); countEl.textContent = "0";
    bar.appendChild(statusEl); bar.appendChild(lab); bar.appendChild(document.createTextNode(" "));
    bar.appendChild(countEl);
    bar.appendChild(btn("연결", grantOrPick));
    bar.appendChild(btn("목록", togglePanel));
    bar.appendChild(btn("내보내기", exportFile, "sub"));
    bar.appendChild(btn("불러오기", importFile, "sub"));
    document.body.appendChild(bar);

    var hint = el("div", "mtn-hint mtn-ui");
    hint.innerHTML = "요소를 <b>더블클릭</b>(링크는 <b>Alt+클릭</b>) → 메모. 메모는 _notes.json에 저장돼요.";
    document.body.appendChild(hint);
    setTimeout(function () { hint.style.transition = "opacity .5s"; hint.style.opacity = "0"; setTimeout(function () { hint.remove(); }, 600); }, 6000);

    panel = el("div", "mtn-panel mtn-ui");
    document.body.appendChild(panel);
    var scT = null;   // 목록 스크롤 위치 기억 — 페이지 이동 후에도 그 자리 복원
    panel.addEventListener("scroll", function () { clearTimeout(scT); scT = setTimeout(function () { ui.scroll = panel.scrollTop; saveUI(); }, 150); });

    editor = el("div", "mtn-editor mtn-ui");
    editor.innerHTML = '<div class="eh"></div><textarea placeholder="여기 떠오르는 걸 그대로 적으세요…"></textarea><div class="mtn-ef"></div>';
    document.body.appendChild(editor);
  }
  function el(t, c) { var e = document.createElement(t); if (c) e.className = c; return e; }
  function btn(txt, fn, sub) { var b = el("span", "mtn-btn" + (sub ? "" : " pri")); b.textContent = txt; b.onclick = fn; return b; }

  function setStatus(kind) {
    if (!statusEl) return;
    statusEl.className = "mtn-dot";
    var map = { saved: ["ok", "파일 저장됨"], nofile: ["", "파일 미연결 · [연결]"], reconnect: ["warn", "재연결 필요 · [연결]"], err: ["err", "저장 실패"] };
    var m = map[kind] || map.nofile;
    if (m[0]) statusEl.classList.add(m[0]);
    statusEl.title = m[1];
  }

  /* ---------- 렌더 ---------- */
  var HL = null;
  function render() {
    if (!layer) return;
    layer.innerHTML = ""; HL = null;
    var a = notes(), i;
    countEl.textContent = String(a.length);
    for (i = 0; i < a.length; i++) placeMark(a[i]);
    renderPanel();
  }
  function resolve(n) { try { return document.querySelector(n.sel); } catch (e) { return null; } }
  function placeMark(n) {
    var target = resolve(n);
    if (!target) { n._orphan = true; return; }
    n._orphan = false;
    var r = target.getBoundingClientRect();
    if (r.width === 0 && r.height === 0) return;
    var m = el("div", "mtn-mark" + (n.done ? " done" : (n.res ? " proc" : "")));
    m.textContent = n.done ? "✓" : "✎";
    m.style.left = (r.right) + "px";
    m.style.top = (r.top) + "px";
    m.title = n.text;
    m.onmouseenter = function () { showHL(r); };
    m.onmouseleave = function () { if (HL) { HL.remove(); HL = null; } };
    m.onclick = function (ev) { ev.stopPropagation(); openEditor(target, ev.clientX, ev.clientY); };
    layer.appendChild(m);
  }
  function showHL(r) {
    if (HL) HL.remove();
    HL = el("div", "mtn-hl");
    HL.style.left = r.left + "px"; HL.style.top = r.top + "px";
    HL.style.width = r.width + "px"; HL.style.height = r.height + "px";
    layer.appendChild(HL);
  }
  var panelMode = ui.mode;  // 'page' | 'all' — 기본 전체
  function totalCount() { var t = 0; Object.keys(store).forEach(function (p) { t += (store[p] || []).length; }); return t; }
  function deleteNote(pg, idx) {
    var a = store[pg] || []; if (idx < 0 || idx >= a.length) return;
    a.splice(idx, 1); saveLS(); persist(); render();
  }
  function toggleDone(pg, idx) {
    var n = (store[pg] || [])[idx]; if (!n) return;
    n.done = !n.done; n.doneTs = nowTs();   // 확인 상태의 시계는 doneTs — 내용(ts)·답글(resTs)과 분리
    saveLS(); persist(); render();
  }

  // 목록 클릭=위치만 / 더블클릭=메모 팝업 — 다른 화면이면 이동 후 실행(대기 지시 저장)
  var JUMP_KEY = "mockup_notes_jump:" + FOLDER;
  function setJump(pg, key, act) { try { localStorage.setItem(JUMP_KEY, JSON.stringify({ pg: pg, key: key, act: act })); } catch (e) {} }
  function locateRow(pg, idx) {
    var n = (store[pg] || [])[idx]; if (!n) return;
    if (pg !== PAGE) { setJump(pg, n.key, "locate"); location.href = pg + ".html"; return; }
    var t = resolve(n); if (!t) return;
    t.scrollIntoView({ block: "center", behavior: "smooth" });
    setTimeout(function () { var rc = t.getBoundingClientRect(); showHL(rc); setTimeout(function () { if (HL) { HL.remove(); HL = null; } }, 1500); }, 300);
  }
  function editRow(pg, idx) {
    var n = (store[pg] || [])[idx]; if (!n) return;
    if (pg !== PAGE) { setJump(pg, n.key, "edit"); location.href = pg + ".html"; return; }
    var t = resolve(n); if (!t) return;
    t.scrollIntoView({ block: "center", behavior: "smooth" });
    openEditorLater(t);
  }
  function runJump() {
    var j; try { j = JSON.parse(localStorage.getItem(JUMP_KEY) || "null"); } catch (e) { j = null; }
    if (!j || j.pg !== PAGE) return;
    try { localStorage.removeItem(JUMP_KEY); } catch (e) {}
    var a = notes(), i, idx = -1; for (i = 0; i < a.length; i++) if (a[i].key === j.key) { idx = i; break; }
    if (idx < 0) return;
    if (j.act === "edit") editRow(PAGE, idx); else locateRow(PAGE, idx);
  }

  function renderPanel() {
    var i, all = [];  // {pg, idx, n} — 순서: 페이지별 → 생성순 (해소돼도 자리 유지)
    if (panelMode === "page") { var a = notes(); for (i = 0; i < a.length; i++) all.push({ pg: PAGE, idx: i, n: a[i] }); }
    else { Object.keys(store).sort().forEach(function (pg) { (store[pg] || []).forEach(function (n, k) { all.push({ pg: pg, idx: k, n: n }); }); }); }
    var openN = 0, procN = 0, doneN = 0;
    for (i = 0; i < all.length; i++) { var m0 = all[i].n; if (m0.done) doneN++; else if (m0.res) procN++; else openN++; }
    var rows = ui.showDone ? all : all.filter(function (r) { return !r.n.done; });  // 해소는 버튼 켤 때만 보임

    var head = '<div class="mtn-sticky mtn-ui">'   // 상단 두 줄은 스크롤과 무관하게 고정
      + '<div class="mtn-ph mtn-ui"><span class="mtn-tabs">'
      + '<span class="mtn-tab' + (panelMode === "page" ? " on" : "") + '" data-m="page">이 화면 ' + notes().length + '</span>'
      + '<span class="mtn-tab' + (panelMode === "all" ? " on" : "") + '" data-m="all">전체 ' + totalCount() + '</span>'
      + '</span><span class="mtn-btn" data-x>닫기</span></div>'
      + '<div class="mtn-sub2 mtn-ui"><b>🔴 이슈 ' + openN + '</b>' + (procN ? ' · <b style="color:#3457ff">🔵 처리됨 ' + procN + '</b>' : '')
      + '<span class="mtn-donetoggle' + (ui.showDone ? " on" : "") + '" data-dt>' + (ui.showDone ? "✓ 해소 " + doneN + " 숨기기" : "✓ 해소 " + doneN + " 보기") + '</span>'
      + '<span class="mtn-hint2">클릭=위치 · 더블클릭=메모</span></div>'
      + '</div>';

    var body = "";
    if (!rows.length) body = '<div class="mtn-empty">' + (openN === 0 && doneN > 0 ? "열린 이슈가 없어요 — 모두 해소됨. [해소 보기]로 확인하세요." : (panelMode === "all" ? "아직 메모가 하나도 없어요." : "이 화면엔 메모가 없어요. 요소를 더블클릭해 보세요.")) + '</div>';
    for (i = 0; i < rows.length; i++) {
      var r0 = rows[i], n = r0.n;
      var proc = (!n.done && n.res) ? " proc" : "";
      var cls = "mtn-item" + ((r0.pg === PAGE && n._orphan) ? " orph" : "") + (n.done ? " done" : "") + proc;
      var pgTag = (panelMode === "all") ? '<span class="mtn-pg">' + esc(r0.pg) + '</span>' : '';
      body += '<div class="' + cls + '" data-p="' + esc(r0.pg) + '" data-i="' + r0.idx + '">'
        + '<span class="mtn-acts">'
        + '<span class="mtn-chk" data-done title="' + (n.done ? "이슈로 되돌리기" : "확인 — 해소 처리") + '">' + (n.done ? "↩ 되돌리기" : "확인") + '</span>'
        + '<span class="mtn-del" data-del title="삭제">✕</span></span>'
        + '<div class="lb">' + pgTag + (n._orphan && r0.pg === PAGE ? "⚠ 요소 못 찾음 · " : "") + (proc ? '<span class="mtn-procb">처리됨 · 확인 대기</span> ' : '') + esc(n.label) + '</div>'
        + '<div class="tx">' + esc(n.text) + '</div>'
        + (n.res ? '<div class="rx">↳ 클로드: ' + esc(n.res) + '</div>' : '')
        + '</div>';
    }
    var keepScroll = panel.scrollTop;   // 확인·갱신 때 목록이 튀지 않게 — 스크롤 유지
    panel.innerHTML = head + body;
    panel.scrollTop = keepScroll;
    panel.querySelector("[data-x]").onclick = togglePanel;
    var dt = panel.querySelector("[data-dt]"); if (dt) dt.onclick = function () { ui.showDone = !ui.showDone; saveUI(); renderPanel(); };
    var tabs = panel.querySelectorAll(".mtn-tab");
    for (i = 0; i < tabs.length; i++) tabs[i].onclick = (function (m) { return function () { panelMode = m; ui.mode = m; saveUI(); renderPanel(); }; })(tabs[i].getAttribute("data-m"));

    var items = panel.querySelectorAll(".mtn-item");
    for (i = 0; i < items.length; i++) {
      var it = items[i], pg = it.getAttribute("data-p"), idx = parseInt(it.getAttribute("data-i"), 10);
      it.querySelector("[data-del]").onclick = (function (pg, idx) { return function (ev) { ev.stopPropagation(); var n = (store[pg] || [])[idx]; if (confirm('이 메모를 지울까요?\n\n“' + ((n && n.text) || "").slice(0, 60) + '”')) deleteNote(pg, idx); }; })(pg, idx);
      it.querySelector("[data-done]").onclick = (function (pg, idx) { return function (ev) { ev.stopPropagation(); toggleDone(pg, idx); }; })(pg, idx);
      var timer = { id: null };
      it.onclick = (function (pg, idx, timer) { return function () { clearTimeout(timer.id); timer.id = setTimeout(function () { locateRow(pg, idx); }, 230); }; })(pg, idx, timer);
      it.ondblclick = (function (pg, idx, timer) { return function () { clearTimeout(timer.id); editRow(pg, idx); }; })(pg, idx, timer);
    }
  }
  function rowNote(pg, idx) { return (store[pg] || [])[idx]; }
  function openEditorLater(t) { setTimeout(function () { var r = t.getBoundingClientRect(); openEditor(t, Math.min(r.right, innerWidth - 320), Math.max(r.top, 60)); }, 350); }
  function esc(s) { return (s || "").replace(/[&<>]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c]; }); }
  function togglePanel() { panel.classList.toggle("open"); ui.open = panel.classList.contains("open"); saveUI(); if (ui.open) { renderPanel(); panel.scrollTop = ui.scroll || 0; } }

  /* ---------- 에디터 ---------- */
  var curEl = null;
  function openEditor(target, x, y) {
    curEl = target;
    var n = findNote(keyOf(target));
    editor.querySelector(".eh").innerHTML = "📍 " + esc(labelOf(target)) + (n ? '<br><span style="color:#8a8f98">' + (n.ts || "") + "</span>" : "");
    var ta = editor.querySelector("textarea"); ta.value = n ? n.text : "";
    var ef = editor.querySelector(".mtn-ef"); ef.innerHTML = "";
    var save = btn("저장", function () { upsert(curEl, ta.value); closeEditor(); });
    var del = btn("삭제", function () { upsert(curEl, ""); closeEditor(); }, "sub");
    var close = btn("닫기", closeEditor, "sub");
    ef.appendChild(del); ef.appendChild(close); ef.appendChild(save);
    editor.style.left = Math.max(8, Math.min(x, innerWidth - 312)) + "px";
    editor.style.top = Math.max(8, Math.min(y, innerHeight - 200)) + "px";
    editor.classList.add("open");
    setTimeout(function () { ta.focus(); }, 20);
    ta.onkeydown = function (e) { if (e.key === "Escape") closeEditor(); if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) { upsert(curEl, ta.value); closeEditor(); } };
  }
  function closeEditor() { editor.classList.remove("open"); curEl = null; }

  /* ---------- 입력 이벤트 ---------- */
  function inUI(t) { return t.closest && t.closest(".mtn-ui"); }
  document.addEventListener("dblclick", function (e) {
    if (inUI(e.target)) return;
    e.preventDefault();
    openEditor(e.target, e.clientX, e.clientY);
  });
  document.addEventListener("click", function (e) {
    if (e.altKey && !inUI(e.target)) { e.preventDefault(); e.stopPropagation(); openEditor(e.target, e.clientX, e.clientY); }
  }, true);
  ["scroll", "resize"].forEach(function (ev) { window.addEventListener(ev, function () { if (layer && notes().length) requestAnimationFrame(render); }, true); });
  setInterval(function () { if (layer && notes().length) render(); }, 1200);

  /* ---------- 시작 ---------- */
  function boot() {
    loadUI(); panelMode = ui.mode; loadLS(); build(); setStatus(canFS ? "nofile" : "nofile"); render(); tryReconnect();
    if (ui.open) { panel.classList.add("open"); renderPanel(); panel.scrollTop = ui.scroll || 0; }   // 화면이 바뀌어도 목록은 계속 떠 있고, 보던 위치 그대로
    setTimeout(runJump, 200);   // 다른 화면에서 넘어온 위치이동/메모열기 지시 실행
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot); else boot();
})();
