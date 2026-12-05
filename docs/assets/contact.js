(function () {
  "use strict";
  var $ = function (id) { return document.getElementById(id); };
  var api = window.protexApi;
  function msg(t, bad) { var m = $("msg"); m.textContent = t; m.style.color = bad ? "#c0392b" : ""; }
  if (!api.ready()) { msg("受け付けは、まだ設定されていません (assets/config.js の endpoint)。", true); $("send").disabled = true; }
  $("send").addEventListener("click", function () {
    var email = $("c-mail").value.trim(), body = $("c-body").value.trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { msg("返信用のメールアドレスを、正しく書いてください。", true); $("c-mail").focus(); return; }
    if (body.length < 3) { msg("内容を書いてください。", true); $("c-body").focus(); return; }
    if (!$("c-ok").checked) { msg("メールアドレスの扱いに、同意してください。", true); return; }
    if ($("c-hp").value) return;
    $("send").disabled = true;
    api.post({ kind: "private", email: email, type: $("c-type").value, title: $("c-title").value.trim(), body: body, hp: $("c-hp").value }).then(function () {
      msg("送りました。ご返信は、入力したメールアドレスに届きます (少し時間がかかります)。迷惑メールのフォルダも、見てください。");
      $("c-body").value = ""; $("c-title").value = "";
    }).catch(function (e) { msg("送信に失敗しました: " + e, true); }).then(function () { $("send").disabled = false; });
  });
})();