(function () {
  "use strict";
  if ((window.PROTEX_CONFIG || {}).feedbackOpen !== true) {      // 準備中: ページの中身を差し替えて、何も動かさない
    var mn = document.querySelector("main");
    if (mn) { mn.textContent = ""; var h = document.createElement("h1"); h.textContent = "準備中"; var p = document.createElement("p"); p.textContent = "このページ (質問・意見の受け付け) は、まだ準備中です。不具合や要望は、GitHub の Issue から連絡できます。"; var a = document.createElement("a"); a.href = "https://github.com/protex-latex/protex-latex.github.io/issues"; a.target = "_blank"; a.rel = "noopener"; a.textContent = "GitHub の Issue を開く"; mn.appendChild(h); mn.appendChild(p); mn.appendChild(a); }
    return;
  }
  var $ = function (id) { return document.getElementById(id); };
  var api = window.protexApi;
  function msg(t, bad) { var m = $("msg"); m.textContent = t; m.style.color = bad ? "#c0392b" : ""; }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }

  function render(items) {
    var box = $("list"); box.textContent = "";
    if (!items.length) { box.appendChild(el("p", "small", "まだ、回答のついた質問はありません。")); return; }
    items.forEach(function (it) {
      var card = el("div", "qa");
      var q = el("div", "q"); q.appendChild(el("strong", null, "Q. ")); q.appendChild(document.createTextNode(it.question));
      var meta = el("div", "small", (it.name ? it.name + " さん " : "匿名 ") + (it.date || ""));
      var a = el("div", "a"); a.appendChild(el("strong", null, "A. ")); a.appendChild(document.createTextNode(it.answer));
      var am = el("div", "small", "管理者より" + (it.answered ? " " + it.answered : ""));
      card.appendChild(q); card.appendChild(meta); card.appendChild(a); card.appendChild(am); box.appendChild(card);
    });
  }
  function load() {
    if (!api.ready()) { $("list").textContent = ""; $("list").appendChild(el("p", "small", "質問と回答の受け付けは、まだ設定されていません (assets/config.js の endpoint)。")); $("ask").disabled = true; return; }
    api.qa().then(function (r) { render((r && r.items) || []); }).catch(function () {
      $("list").textContent = ""; $("list").appendChild(el("p", "small", "回答を読み込めませんでした。しばらくしてから、もう一度開いてください。"));
    });
  }
  $("ask").addEventListener("click", function () {
    var q = $("q-body").value.trim();
    if (q.length < 3) { msg("質問を書いてください。", true); $("q-body").focus(); return; }
    if ($("q-hp").value) return;
    if (!api.ready()) { msg("受け付けは、まだ設定されていません。", true); return; }
    $("ask").disabled = true;
    api.post({ kind: "question", name: $("q-name").value.trim(), question: q, hp: $("q-hp").value }).then(function () {
      msg("質問を受け付けました。回答されると、このページに載ります (すぐには載りません)。");
      $("q-body").value = "";
    }).catch(function (e) { msg("送信に失敗しました: " + e, true); }).then(function () { $("ask").disabled = false; });
  });
  load();
})();