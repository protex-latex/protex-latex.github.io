/**
 * ProTeX 意見箱・質問と回答の受け取り (Google Apps Script)。
 *   サイトの 3 つの入口から届いたものを、あなたの Google アカウントのスプレッドシート「ProTeX 意見箱」に保存する。
 *     意見       : 「意見・要望」(写真つき)。写真は、ドライブのフォルダ「ProTeX 意見箱」に保存
 *     質問(公開) : 「質問と回答」。あなたが「回答」の列に書くと、サイトのページに質問と回答が載る
 *     非公開     : 「非公開で相談」。返信用のメールアドレスつき。「返信」の列に書くと、自動でメールを返す
 *   見られるのは、このスクリプトを作った人 (あなた) だけ (「質問(公開)」の回答つきのものは、サイトに公開される)。
 * 設定の手順は FEEDBACK_SETUP.md を見る。
 */
var MAX_IMAGES = 5;
var MAX_IMAGE_BYTES = 5 * 1024 * 1024;
var TAB_FEEDBACK = '意見', TAB_QA = '質問(公開)', TAB_PRIVATE = '非公開';
var H_FEEDBACK = ['日時', 'ID', '種類', '件名', '内容', '再現手順・エラー', 'OS', 'TeX', 'ProTeX', '連絡先', '写真 (ドライブ)'];
var H_QA = ['日時', 'ID', '名前', '質問', '回答 (ここに書くと、サイトに載る)', '回答の日時', '載せない (○を入れる)'];
var H_PRIVATE = ['日時', 'ID', '返信用のメール', '種類', '件名', '内容', '返信 (ここに書くと、メールで送る)', '送った日時'];

// ---------- 入口 ----------
function doGet(e) {
  var action = e && e.parameter && e.parameter.action;
  if (action === 'qa') return out_({ ok: true, items: published_() });
  return out_({ ok: true, name: 'protex-feedback' });
}

function doPost(e) {
  try {
    var d = JSON.parse(e.postData.contents);
    if (d.hp) return out_({ ok: true });                                   // 迷惑投稿 (ロボット) は、何もせず終わる
    var kind = d.kind || 'feedback';
    if (kind === 'question') return out_(question_(d));
    if (kind === 'private') return out_(private_(d));
    return out_(feedback_(d));
  } catch (err) {
    return out_({ ok: false, error: String(err) });
  }
}

function id_() { return Utilities.formatDate(new Date(), 'Asia/Tokyo', 'yyyyMMdd-HHmmss') + '-' + Math.random().toString(36).slice(2, 6); }
function tooFast_(key, secs) {                                              // 同じ入口に、短い間に続けて送られたら断る
  var p = PropertiesService.getScriptProperties(), now = Date.now(), last = Number(p.getProperty(key) || 0);
  if (now - last < secs * 1000) return true;
  p.setProperty(key, String(now)); return false;
}
function notify_(subject, body, replyTo) {
  var me = Session.getEffectiveUser().getEmail();
  if (!me) return;
  var opt = {}; if (replyTo) opt.replyTo = replyTo;
  MailApp.sendEmail(me, subject, body + '\n\nスプレッドシート: ' + ss_().getUrl(), opt);
}

// ---------- 意見 (写真つき) ----------
function feedback_(d) {
  var id = id_(), links = [], folder = folder_();
  (d.images || []).slice(0, MAX_IMAGES).forEach(function (im, i) {
    if (!im || !/^image\//.test(String(im.type))) return;
    var bytes = Utilities.base64Decode(String(im.data || ''));
    if (bytes.length > MAX_IMAGE_BYTES) return;
    var name = id + '-' + (i + 1) + '-' + String(im.name || 'image').replace(/[^\w.\-]/g, '_').slice(0, 60);
    links.push(folder.createFile(Utilities.newBlob(bytes, im.type, name)).getUrl() + (im.caption ? ' (' + String(im.caption).slice(0, 100) + ')' : ''));
  });
  tab_(TAB_FEEDBACK, H_FEEDBACK).appendRow([new Date(), id, cell_(d.type), cell_(d.title, 200), cell_(d.body, 5000), cell_(d.steps, 5000),
    cell_(d.os, 50), cell_(d.engine, 50), cell_(d.version, 50), cell_(d.contact, 200), links.join('\n')]);
  notify_('[ProTeX 意見] ' + String(d.title || '').slice(0, 80), '種類: ' + d.type + '\n\n' + String(d.body || '').slice(0, 3000) + '\n\n写真: ' + links.length + ' 枚');
  return { ok: true, id: id };
}

// ---------- 質問 (公開): 回答が書かれたものだけが、サイトに載る ----------
function question_(d) {
  var q = String(d.question || '').trim();
  if (q.length < 3) return { ok: false, error: 'short' };
  if (tooFast_('LAST_Q', 10)) return { ok: false, error: 'wait' };
  var id = id_();
  tab_(TAB_QA, H_QA).appendRow([new Date(), id, cell_(d.name || '', 40), cell_(q, 2000), '', '', '']);
  notify_('[ProTeX 質問] ' + q.slice(0, 60), (d.name ? d.name + ' さんから\n\n' : '') + q.slice(0, 2000) + '\n\n→ スプレッドシートの「' + TAB_QA + '」の「回答」の列に書くと、サイトに載ります。');
  return { ok: true, id: id };
}
function published_() {
  var cache = CacheService.getScriptCache(), hit = cache.get('qa');
  if (hit) return JSON.parse(hit);
  var sh = tab_(TAB_QA, H_QA), rows = sh.getDataRange().getValues(), items = [];
  for (var i = 1; i < rows.length; i++) {
    var r = rows[i];
    if (!String(r[4]).trim() || String(r[6]).trim()) continue;              // 回答が空、または「載せない」のものは載せない
    items.push({ id: String(r[1]), date: fmt_(r[0]), name: String(r[2] || ''), question: String(r[3]), answer: String(r[4]), answered: r[5] ? fmt_(r[5]) : '' });
  }
  items.reverse();
  var s = JSON.stringify(items); if (s.length < 90000) cache.put('qa', s, 60);
  return items;
}
function fmt_(v) { try { return Utilities.formatDate(new Date(v), 'Asia/Tokyo', 'yyyy-MM-dd'); } catch (e) { return ''; } }

// ---------- 非公開の相談: 返信用のメールアドレスつき。回答は、メールで返す ----------
function private_(d) {
  var mail = String(d.email || '').trim();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(mail) || mail.length > 200) return { ok: false, error: 'email' };
  var body = String(d.body || '').trim();
  if (body.length < 3) return { ok: false, error: 'short' };
  if (tooFast_('LAST_P', 10)) return { ok: false, error: 'wait' };
  var id = id_();
  tab_(TAB_PRIVATE, H_PRIVATE).appendRow([new Date(), id, cell_(mail, 200), cell_(d.type || '', 30), cell_(d.title || '', 200), cell_(body, 5000), '', '']);
  notify_('[ProTeX 非公開] ' + String(d.title || body).slice(0, 60), '返信先: ' + mail + '\n種類: ' + d.type + '\n\n' + body.slice(0, 3000) + '\n\n→ このメールに返信すると、相手に届きます。または、スプレッドシートの「' + TAB_PRIVATE + '」の「返信」の列に書くと、自動で送られます。', mail);
  return { ok: true, id: id };
}
// 「返信」の列に書かれたものを、メールで送る (5 分ごとに自動で動かす: installTriggers)
function sendReplies() {
  var sh = tab_(TAB_PRIVATE, H_PRIVATE), rows = sh.getDataRange().getValues();
  for (var i = 1; i < rows.length; i++) {
    var r = rows[i];
    if (!String(r[6]).trim() || String(r[7]).trim()) continue;
    MailApp.sendEmail({ to: String(r[2]), subject: 'Re: ' + (r[4] || 'ProTeX へのご連絡'), name: 'ProTeX',
      body: String(r[6]) + '\n\n----\nいただいたご連絡:\n' + String(r[5]) });
    sh.getRange(i + 1, 8).setValue(new Date());
  }
}

// ---------- 道具 ----------
function out_(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }
function cell_(s, n) {                                                       // 数式として読まれないようにする
  s = String(s == null ? '' : s).slice(0, n || 100);
  return /^[=+\-@]/.test(s) ? "'" + s : s;
}
function folder_() {
  var p = PropertiesService.getScriptProperties(), id = p.getProperty('FOLDER_ID');
  if (id) { try { return DriveApp.getFolderById(id); } catch (e) {} }
  var f = DriveApp.createFolder('ProTeX 意見箱'); p.setProperty('FOLDER_ID', f.getId()); return f;
}
function ss_() {
  var p = PropertiesService.getScriptProperties(), id = p.getProperty('SHEET_ID');
  if (id) { try { return SpreadsheetApp.openById(id); } catch (e) {} }
  var ss = SpreadsheetApp.create('ProTeX 意見箱'); p.setProperty('SHEET_ID', ss.getId());
  var first = ss.getSheets()[0]; first.setName(TAB_FEEDBACK); first.appendRow(H_FEEDBACK);
  return ss;
}
function tab_(name, headers) {
  var ss = ss_(), sh = ss.getSheetByName(name);
  if (!sh) { sh = ss.insertSheet(name); sh.appendRow(headers); sh.setFrozenRows(1); }
  return sh;
}

// 最初に 1 回だけ、手で実行する (エディタの「実行」で setup を選ぶ): 権限を許可し、シートとフォルダを作り、返信の自動送信を設定する
function setup() { tab_(TAB_FEEDBACK, H_FEEDBACK); tab_(TAB_QA, H_QA); tab_(TAB_PRIVATE, H_PRIVATE); folder_(); installTriggers(); Logger.log('準備できました: ' + ss_().getUrl()); }
function installTriggers() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'sendReplies') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('sendReplies').timeBased().everyMinutes(5).create();
}