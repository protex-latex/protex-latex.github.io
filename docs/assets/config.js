// サイトの設定。公開するときに、自分の値に書き換えてください (空のものは、その機能が使えない旨を画面に出します)。
window.PROTEX_CONFIG = {
  // GitHub のリポジトリ (例: "https://github.com/ユーザー名/protex")。意見を「Issue」として送るボタンと、ダウンロードの案内に使う
  repoUrl: "https://github.com/protex-latex/protex-latex.github.io",
  // 意見をメールで送る宛先 (空ならメールのボタンを出さない)。個人のアドレスを公開したくないときは空のままにする
  mailto: "",
  // 意見を送信する窓口 (自分で用意した、またはフォーム受付サービスの URL)。空なら「送信」は使えず、「保存・書き出し・Issue・メール」だけ使える
  // 受け取る側: multipart/form-data で type, title, body, os, engine, version, steps, contact と、images (複数ファイル) を POST で受け取る
  endpoint: "",
  // 意見・質問のページ (質問と回答・意見・要望・非公開で相談) を開くか。false のあいだは、メニューから消え、ページは「準備中」になる。
  // 受け取りの設定 (tools/FEEDBACK_SETUP.md) が済んだら、true にする
  feedbackOpen: false,
  // endpoint の種類: "gas" = Google Apps Script (tools/feedback_receiver.gs。自分の Google アカウントだけが見られる)、"multipart" = 上の形式で受け取る自前の窓口
  endpointType: "gas",
  maxImages: 5,
  maxImageMB: 5,
  // 添付した写真を縮小して (最大辺 px)、撮影場所などの情報を消す
  resizeMaxPx: 1600
};