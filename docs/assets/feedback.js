(function () {
  "use strict";
  if ((window.PROTEX_CONFIG || {}).feedbackOpen !== true) {      // 準備中: ページの中身を差し替えて、何も動かさない
    var mn = document.querySelector("main");
    if (mn) { mn.textContent = ""; var h = document.createElement("h1"); h.textContent = "準備中"; var p = document.createElement("p"); p.textContent = "このページ (質問・意見の受け付け) は、まだ準備中です。不具合や要望は、GitHub の Issue から連絡できます。"; var a = document.createElement("a"); a.href = "https://github.com/protex-latex/protex-latex.github.io/issues"; a.target = "_blank"; a.rel = "noopener"; a.textContent = "GitHub の Issue を開く"; mn.appendChild(h); mn.appendChild(p); mn.appendChild(a); }
    return;
  }
  var C = window.PROTEX_CONFIG || {};
  var MAXN = C.maxImages || 5, MAXMB = C.maxImageMB || 5, MAXPX = C.resizeMaxPx || 1600;
  var $ = function (id) { return document.getElementById(id); };
  var images = [];            // { name, type, blob, url, caption }
  var TYPES = { bug: "不具合・エラー", improve: "改善してほしい点", request: "新しい機能の要望", doc: "説明・サイトの分かりにくい所", question: "質問", other: "その他" };

  function msg(t, bad) { var m = $("msg"); m.textContent = t; m.style.color = bad ? "#c0392b" : ""; }

  // ---------- 画像 ----------
  function info() { $("imginfo").textContent = "添付 " + images.length + " / " + MAXN + " 枚 (1 枚 " + MAXMB + " MB まで)"; }
  function render() {
    var box = $("thumbs"); box.textContent = "";
    images.forEach(function (im, i) {
      var d = document.createElement("div"); d.className = "thumb";
      var img = document.createElement("img"); img.src = im.url; img.alt = im.caption || im.name;
      var x = document.createElement("button"); x.type = "button"; x.textContent = "×"; x.title = "外す";
      x.addEventListener("click", function () { URL.revokeObjectURL(im.url); images.splice(i, 1); render(); });
      var cap = document.createElement("input"); cap.type = "text"; cap.placeholder = "写真の説明 (任意)"; cap.value = im.caption || "";
      cap.addEventListener("input", function () { im.caption = cap.value; });
      d.appendChild(img); d.appendChild(x); d.appendChild(cap); box.appendChild(d);
    });
    info();
  }
  function shrink(file) {
    return new Promise(function (resolve) {
      var url = URL.createObjectURL(file), img = new Image();
      img.onload = function () {
        var s = Math.min(1, MAXPX / Math.max(img.width, img.height));
        var cv = document.createElement("canvas"); cv.width = Math.round(img.width * s); cv.height = Math.round(img.height * s);
        cv.getContext("2d").drawImage(img, 0, 0, cv.width, cv.height);   // canvas に描き直すので Exif は残らない
        URL.revokeObjectURL(url);
        cv.toBlob(function (b) { resolve(b || file); }, "image/jpeg", 0.85);
      };
      img.onerror = function () { URL.revokeObjectURL(url); resolve(file); };
      img.src = url;
    });
  }
  async function addFiles(list) {
    var files = Array.prototype.slice.call(list).filter(function (f) { return /^image\//.test(f.type); });
    if (!files.length) { msg("画像ファイルではありません。", true); return; }
    for (var k = 0; k < files.length; k++) {
      if (images.length >= MAXN) { msg("画像は " + MAXN + " 枚までです。", true); break; }
      var f = files[k], blob = f, name = f.name || ("貼り付け-" + Date.now() + ".png"), type = f.type;
      if ($("f-resize").checked && f.type !== "image/gif") { blob = await shrink(f); type = blob.type || f.type; name = name.replace(/\.[^.]+$/, "") + (type === "image/jpeg" ? ".jpg" : ""); }
      if (blob.size > MAXMB * 1024 * 1024) { msg(name + " は " + MAXMB + " MB を超えています。", true); continue; }
      images.push({ name: name, type: type, blob: blob, url: URL.createObjectURL(blob), caption: "" });
    }
    render();
  }
  $("pick").addEventListener("click", function () { $("file").click(); });
  $("file").addEventListener("change", function (e) { addFiles(e.target.files); e.target.value = ""; });
  var drop = $("drop");
  ["dragenter", "dragover"].forEach(function (ev) { drop.addEventListener(ev, function (e) { e.preventDefault(); drop.classList.add("over"); }); });
  ["dragleave", "drop"].forEach(function (ev) { drop.addEventListener(ev, function (e) { e.preventDefault(); drop.classList.remove("over"); }); });
  drop.addEventListener("drop", function (e) { addFiles(e.dataTransfer.files); });
  document.addEventListener("paste", function (e) {
    var items = (e.clipboardData && e.clipboardData.items) || [], fs = [];
    for (var i = 0; i < items.length; i++) if (items[i].kind === "file" && /^image\//.test(items[i].type)) fs.push(items[i].getAsFile());
    if (fs.length) { e.preventDefault(); addFiles(fs); }
  });

  // ---------- 入力の取り出し ----------
  function val(id) { return $(id).value.trim(); }
  function collect() {
    return { type: val("f-type"), title: val("f-title"), body: val("f-body"), os: val("f-os"), engine: val("f-engine"), version: val("f-ver"), steps: val("f-steps"), contact: val("f-contact") };
  }
  function check(d) {
    if (!d.title) { msg("件名を書いてください。", true); $("f-title").focus(); return false; }
    if (!d.body) { msg("内容を書いてください。", true); $("f-body").focus(); return false; }
    return true;
  }
  function asText(d, withContact) {
    var t = "【" + (TYPES[d.type] || d.type) + "】" + d.title + "\n\n" + d.body + "\n";
    if (d.steps) t += "\n再現の手順 / エラー:\n" + d.steps + "\n";
    var env = [d.version && ("ProTeX " + d.version), d.os, d.engine].filter(Boolean).join(" / ");
    if (env) t += "\n環境: " + env + "\n";
    if (images.length) t += "\n添付した画像: " + images.map(function (im) { return im.name + (im.caption ? " (" + im.caption + ")" : ""); }).join(", ") + "\n";
    if (withContact && d.contact) t += "\n連絡先: " + d.contact + "\n";
    return t;
  }

  // ---------- 保存 (IndexedDB) ----------
  var DB = "protex-feedback";
  function db() {
    return new Promise(function (res, rej) {
      var r = indexedDB.open(DB, 1);
      r.onupgradeneeded = function () { r.result.createObjectStore("items", { keyPath: "id" }); };
      r.onsuccess = function () { res(r.result); }; r.onerror = function () { rej(r.error); };
    });
  }
  function tx(mode, fn) { return db().then(function (d) { return new Promise(function (res, rej) { var t = d.transaction("items", mode), s = t.objectStore("items"), q = fn(s); t.oncomplete = function () { res(q && q.result); }; t.onerror = function () { rej(t.error); }; }); }); }
  function blobToData(b) { return new Promise(function (res) { var r = new FileReader(); r.onload = function () { res(r.result); }; r.readAsDataURL(b); }); }
  async function save() {
    var d = collect(); if (!check(d)) return;
    var imgs = [];
    for (var i = 0; i < images.length; i++) imgs.push({ name: images[i].name, type: images[i].type, caption: images[i].caption, data: await blobToData(images[i].blob) });
    var rec = Object.assign({ id: "fb-" + Date.now(), at: new Date().toISOString(), images: imgs }, d);
    try { await tx("readwrite", function (s) { return s.put(rec); }); msg("このブラウザに保存しました。"); listSaved(); }
    catch (e) { msg("保存できませんでした (ブラウザの設定で保存が禁止されている可能性があります): " + e, true); }
  }
  function download(name, blob) { var a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = name; document.body.appendChild(a); a.click(); a.remove(); setTimeout(function () { URL.revokeObjectURL(a.href); }, 2000); }
  function exportRec(rec) {
    download(rec.id + ".json", new Blob([JSON.stringify(rec, null, 1)], { type: "application/json" }));
  }
  async function exportNow() {
    var d = collect(); if (!check(d)) return;
    var imgs = [];
    for (var i = 0; i < images.length; i++) imgs.push({ name: images[i].name, type: images[i].type, caption: images[i].caption, data: await blobToData(images[i].blob) });
    var rec = Object.assign({ id: "fb-" + Date.now(), at: new Date().toISOString(), images: imgs }, d);
    exportRec(rec);
    images.forEach(function (im) { download(im.name, im.blob); });
    msg("書き出しました (JSON と、写真の元ファイル)。");
  }
  async function listSaved() {
    var box = $("saved");
    var all = [];
    try { all = (await tx("readonly", function (s) { return s.getAll(); })) || []; } catch (e) { all = []; }
    box.textContent = "";
    if (!all.length) { var p = document.createElement("p"); p.className = "small"; p.textContent = "まだありません。"; box.appendChild(p); return; }
    all.sort(function (a, b) { return a.at < b.at ? 1 : -1; });
    all.forEach(function (rec) {
      var it = document.createElement("div"); it.className = "item";
      var h = document.createElement("strong"); h.textContent = "【" + (TYPES[rec.type] || rec.type) + "】" + rec.title; it.appendChild(h);
      var t = document.createElement("div"); t.className = "small"; t.textContent = new Date(rec.at).toLocaleString("ja-JP") + " / 写真 " + (rec.images ? rec.images.length : 0) + " 枚"; it.appendChild(t);
      var b = document.createElement("pre"); b.style.maxHeight = "8rem"; b.textContent = rec.body; it.appendChild(b);
      var a1 = document.createElement("button"); a1.type = "button"; a1.className = "btn sub"; a1.textContent = "書き出す"; a1.addEventListener("click", function () { exportRec(rec); });
      var a2 = document.createElement("button"); a2.type = "button"; a2.className = "btn sub"; a2.textContent = "消す"; a2.style.marginLeft = ".5rem";
      a2.addEventListener("click", async function () { await tx("readwrite", function (s) { return s.delete(rec.id); }); listSaved(); });
      it.appendChild(a1); it.appendChild(a2); box.appendChild(it);
    });
  }

  // ---------- Issue / メール / 送信 ----------
  function openIssue() {
    var d = collect(); if (!check(d)) return;
    if (!C.repoUrl) { msg("GitHub のリポジトリが設定されていません (assets/config.js の repoUrl)。", true); return; }
    var body = asText(d, false); if (body.length > 6000) body = body.slice(0, 6000) + "\n…(長いので省略)";
    var url = C.repoUrl.replace(/\/$/, "") + "/issues/new?title=" + encodeURIComponent("[" + (TYPES[d.type] || d.type) + "] " + d.title) + "&body=" + encodeURIComponent(body);
    window.open(url, "_blank", "noopener");
    msg(images.length ? "Issue の画面を開きました。写真は、その画面に貼り付けて添付してください (「ファイルに書き出す」で元ファイルを保存できます)。" : "Issue の画面を開きました。");
  }
  function openMail() {
    var d = collect(); if (!check(d)) return;
    if (!C.mailto) { msg("メールの宛先が設定されていません (assets/config.js の mailto)。", true); return; }
    var body = asText(d, true); if (body.length > 1800) body = body.slice(0, 1800) + "\n…(長いので省略。全文は書き出したファイルを添付)";
    location.href = "mailto:" + C.mailto + "?subject=" + encodeURIComponent("[ProTeX] " + d.title) + "&body=" + encodeURIComponent(body);
    msg(images.length ? "メールの作成画面を開きました。写真は添付してください (メールの自動添付はできません)。" : "メールの作成画面を開きました。");
  }
  function blobToB64(b) { return blobToData(b).then(function (u) { return String(u).replace(/^data:[^,]*,/, ""); }); }
  async function send() {
    var d = collect(); if (!check(d)) return;
    if (!C.endpoint) { msg("送信窓口が設定されていません (assets/config.js の endpoint)。保存・書き出し・Issue・メールを使ってください。", true); return; }
    if ($("f-hp") && $("f-hp").value) return;                            // ロボットは、何もしない
    var gas = (C.endpointType || "gas") === "gas";
    if (!confirm("入力した文章と写真 " + images.length + " 枚を送ります。\n" + (gas ? "送り先は、このサイトの管理者だけが見られる場所です。" : "送り先: " + C.endpoint) + "\n\nよろしいですか？")) return;
    $("b-send").disabled = true;
    try {
      if (gas) {
        // Google Apps Script: 写真は base64 にして JSON で送る (text/plain にすると、事前の確認 (preflight) が要らない)
        var imgs = [];
        for (var i = 0; i < images.length; i++) imgs.push({ name: images[i].name, type: images[i].type, caption: images[i].caption || "", data: await blobToB64(images[i].blob) });
        var payload = Object.assign({}, d, { kind: "feedback", images: imgs, hp: $("f-hp") ? $("f-hp").value : "" });
        await fetch(C.endpoint, { method: "POST", mode: "no-cors", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify(payload) });
        msg("送信しました。ありがとうございます。(ブラウザの仕組みで、届いたかの確認はできません)");
      } else {
        var fd = new FormData();
        Object.keys(d).forEach(function (k) { fd.append(k, d[k]); });
        images.forEach(function (im, i) { fd.append("images", im.blob, im.name); fd.append("caption" + i, im.caption || ""); });
        var r = await fetch(C.endpoint, { method: "POST", body: fd });
        if (r.ok) msg("送信しました。ありがとうございます。"); else msg("送信に失敗しました (" + r.status + ")。保存・書き出しを使ってください。", true);
      }
    } catch (e) { msg("送信に失敗しました: " + e + "。保存・書き出しを使ってください。", true); }
    $("b-send").disabled = false;
  }
  $("b-save").addEventListener("click", save);
  $("b-export").addEventListener("click", exportNow);
  $("b-issue").addEventListener("click", openIssue);
  $("b-mail").addEventListener("click", openMail);
  $("b-send").addEventListener("click", send);
  $("b-clear").addEventListener("click", async function () { if (confirm("保存した意見をすべて消します。よろしいですか？")) { await tx("readwrite", function (s) { return s.clear(); }); listSaved(); } });
  if (!C.repoUrl) $("b-issue").title = "repoUrl が未設定です";
  if (!C.mailto) $("b-mail").title = "mailto が未設定です";
  if (!C.endpoint) $("b-send").title = "endpoint が未設定です";
  if (C.endpoint && $("privnote")) $("privnote").hidden = false;
  info(); listSaved();
})();