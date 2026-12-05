(function(){
  var pages=[["index.html","はじめに"],["install.html","導入の手順"],["guide.html","使い方"],["reference.html","PDF・コマンド一覧"],["engines.html","他の TeX"],["vscode.html","VS Code 拡張"],["git.html","Git・更新"],["troubleshoot.html","困ったとき"],["qa.html","質問と回答",1],["feedback.html","意見・要望",1],["contact.html","非公開で相談",1]];
  var cur=location.pathname.split("/").pop()||"index.html";
  var h=document.createElement("header");h.className="site";
  var inn=document.createElement("div");inn.className="in";
  var b=document.createElement("a");b.className="brand";b.href="index.html";b.textContent="ProTeX";inn.appendChild(b);
  var nav=document.createElement("nav");
  var FB=(window.PROTEX_CONFIG||{}).feedbackOpen===true;
  pages.forEach(function(p){if(p[2]&&!FB)return;var a=document.createElement("a");a.href=p[0];a.textContent=p[1];if(p[0]===cur)a.className="cur";nav.appendChild(a);nav.appendChild(document.createTextNode(" "));});
  inn.appendChild(nav);h.appendChild(inn);document.body.insertBefore(h,document.body.firstChild);
  var f=document.createElement("footer");
  f.textContent="ProTeX は MIT ライセンスの無料ソフトです。Mathematica・Python・Fortran などの製品とは無関係です。 ";
  var a=document.createElement("a");if(FB){a.href="qa.html";a.textContent="質問はこちら (回答がページに載ります)";}else{a.href="https://github.com/protex-latex/protex-latex.github.io/issues";a.target="_blank";a.rel="noopener";a.textContent="不具合・要望は GitHub の Issue へ";}f.appendChild(a);
  document.body.appendChild(f);
  // コードブロックにコピーボタン
  document.querySelectorAll("pre").forEach(function(pre){
    var btn=document.createElement("button");btn.textContent="コピー";btn.className="btn sub";btn.style.cssText="float:right;padding:.1rem .6rem;font-size:.8rem";
    btn.addEventListener("click",function(){navigator.clipboard&&navigator.clipboard.writeText(pre.innerText.replace(/^コピー\n?/,"")).then(function(){btn.textContent="コピーした";setTimeout(function(){btn.textContent="コピー"},1500)})});
    pre.insertBefore(btn,pre.firstChild);
  });
})();