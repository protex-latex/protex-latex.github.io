// 受け取り側 (Google Apps Script) との通信。assets/config.js の endpoint が空なら、何も送らない
window.protexApi = (function () {
  var C = window.PROTEX_CONFIG || {};
  function ready() { return !!C.endpoint; }
  // JSON を text/plain で送る (事前の確認 (preflight) が要らない)。返事は読めないので、送る操作が終わったかだけが分かる
  function post(payload) {
    return fetch(C.endpoint, { method: "POST", mode: "no-cors", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify(payload) });
  }
  function qa() {
    return fetch(C.endpoint + (C.endpoint.indexOf("?") < 0 ? "?" : "&") + "action=qa").then(function (r) { return r.json(); });
  }
  return { ready: ready, post: post, qa: qa };
})();