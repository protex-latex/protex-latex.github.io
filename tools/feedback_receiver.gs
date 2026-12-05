/**
 * ProTeX 意見箱の受け取り (Google Apps Script)。
 *   サイトの「意見・要望」から送られた文章と写真を、あなたの Google アカウントの
 *   スプレッドシート「ProTeX 意見箱」と、ドライブのフォルダ「ProTeX 意見箱」に保存し、メールで知らせる。
 *   見られるのは、このスクリプトを作った人 (あなた) だけ。
 * 設定の手順は FEEDBACK_SETUP.md を見る。
 */
var MAX_IMAGES = 5;
var MAX_IMAGE_BYTES = 5 * 1024 * 1024;

function doGet() { return out_({ ok: true, name: 'protex-feedback' }); }

function doPost(e) {
  try {
    var d = JSON.parse(e.postData.contents);
    if (d.hp) return out_({ ok: true });                       // 迷惑投稿 (ロボット) は、何もせず終わる
    var id = Utilities.formatDate(new Date(), 'Asia/Tokyo', 'yyyyMMdd-HHmmss') + '-' + Math.random().toString(36).slice(2, 6);
    var links = [];
    var folder = folder_();
    (d.images || []).slice(0, MAX_IMAGES).forEach(function (im, i) {
      if (!im || !/^image\//.test(String(im.type))) return;
      var bytes = Utilities.base64Decode(String(im.data || ''));
      if (bytes.length > MAX_IMAGE_BYTES) return;
      var name = id + '-' + (i + 1) + '-' + String(im.name || 'image').replace(/[^\w.\-]/g, '_').slice(0, 60);
      var f = folder.createFile(Utilities.newBlob(bytes, im.type, name));
      links.push(f.getUrl() + (im.caption ? ' (' + String(im.caption).slice(0, 100) + ')' : ''));
    });
    sheet_().appendRow([new Date(), id, cell_(d.type), cell_(d.title, 200), cell_(d.body, 5000), cell_(d.steps, 5000),
                        cell_(d.os, 50), cell_(d.engine, 50), cell_(d.version, 50), cell_(d.contact, 200), links.join('\n')]);
    var me = Session.getEffectiveUser().getEmail();
    if (me) MailApp.sendEmail(me, '[ProTeX 意見箱] ' + String(d.title || '').slice(0, 80),
      '種類: ' + d.type + '\n\n' + String(d.body || '').slice(0, 3000) + '\n\n写真: ' + links.length + ' 枚\nスプレッドシート: ' + sheet_().getParent().getUrl());
    return out_({ ok: true, id: id });
  } catch (err) {
    return out_({ ok: false, error: String(err) });
  }
}

function out_(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }
function cell_(s, n) {                                          // 数式として読まれないようにする
  s = String(s == null ? '' : s).slice(0, n || 100);
  return /^[=+\-@]/.test(s) ? "'" + s : s;
}
function folder_() {
  var p = PropertiesService.getScriptProperties();
  var id = p.getProperty('FOLDER_ID');
  if (id) { try { return DriveApp.getFolderById(id); } catch (e) {} }
  var f = DriveApp.createFolder('ProTeX 意見箱');
  p.setProperty('FOLDER_ID', f.getId());
  return f;
}
function sheet_() {
  var p = PropertiesService.getScriptProperties();
  var id = p.getProperty('SHEET_ID');
  if (id) { try { return SpreadsheetApp.openById(id).getSheets()[0]; } catch (e) {} }
  var ss = SpreadsheetApp.create('ProTeX 意見箱');
  ss.getSheets()[0].appendRow(['日時', 'ID', '種類', '件名', '内容', '再現手順・エラー', 'OS', 'TeX', 'ProTeX', '連絡先', '写真 (ドライブ)']);
  p.setProperty('SHEET_ID', ss.getId());
  return ss.getSheets()[0];
}

// 最初に 1 回だけ、手で実行して、権限を許可する (エディタの「実行」で setup を選ぶ)
function setup() { sheet_(); folder_(); Logger.log('準備できました: ' + sheet_().getParent().getUrl()); }