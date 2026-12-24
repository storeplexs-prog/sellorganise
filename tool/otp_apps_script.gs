/**
 * SellOrganise login codes (OTP) - Google Apps Script web app.
 * Runs as sellorganise@gmail.com (Editor on the Firebase project).
 * All SellOrganise emails (login codes, welcome links, password resets)
 * go out from this account.
 * - action "send":   emails a 6-digit code to the signed-in user.
 * - action "verify": checks the code, marks the email verified in Firebase,
 *                    and opens access for 12 hours (otp/{uid}.until).
 * The app sends the user's Firebase ID token, so only real signed-in users
 * can ask for a code, and only for their own email.
 */
const PROJECT = 'sellorganise-6878f';
const HOURS_OPEN = 12;

function doPost(e) {
  try {
    const req = JSON.parse(e.postData.contents || '{}');
    if (req.action === 'reset') return out_(reset_(String(req.email || '').trim().toLowerCase()));
    const user = lookup_(req.idToken);
    if (!user) return out_({ ok: false, error: 'Please sign in again.' });
    if (String(req.action).indexOf('api_') === 0) return out_(apiAction_(user, req));
    if (req.action === 'send') return out_(send_(user));
    if (req.action === 'verify') return out_(verify_(user, String(req.code || '').trim()));
    if (req.action === 'invite') return out_(invite_(user, req));
    if (req.action === 'remove') return out_(remove_(user, req));
    return out_({ ok: false, error: 'Unknown action' });
  } catch (err) {
    return out_({ ok: false, error: String(err) });
  }
}

function doGet() {
  return out_({ ok: true, service: 'SellOrganise OTP' });
}

function out_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}

function hash_(s) {
  return Utilities.base64Encode(Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, s + PROJECT));
}

function lookup_(idToken) {
  if (!idToken) return null;
  // Checked by Firebase itself; the script's own Google login pays for the call.
  const r = UrlFetchApp.fetch('https://identitytoolkit.googleapis.com/v1/accounts:lookup', {
    method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken(), 'x-goog-user-project': PROJECT },
    payload: JSON.stringify({ idToken: idToken }),
  });
  if (r.getResponseCode() !== 200) return null;
  const u = (JSON.parse(r.getContentText()).users || [])[0];
  if (!u || !u.email) return null;
  return { uid: u.localId, email: String(u.email).toLowerCase() };
}

function send_(user) {
  const cache = CacheService.getScriptCache();
  const sent = Number(cache.get('sent_' + user.uid) || 0);
  if (sent >= 5) return { ok: false, error: 'Too many codes. Please try again in 10 minutes.' };
  const code = String(Math.floor(100000 + Math.random() * 900000));
  cache.put('otp_' + user.uid, hash_(code), 600);
  cache.put('sent_' + user.uid, String(sent + 1), 600);
  cache.put('fail_' + user.uid, '0', 600);
  mail_({
    to: user.email,
    name: 'SellOrganise',
    subject: 'SellOrganise login code: ' + code,
    htmlBody:
      '<div style="font-family:Arial,sans-serif;max-width:420px;margin:auto;padding:24px;border:1px solid #e7e5e0;border-radius:16px">' +
      '<h2 style="margin:0 0 8px;color:#111827">SellOrganise</h2>' +
      '<p style="color:#6b7280">Your login code is:</p>' +
      '<div style="font-size:34px;font-weight:800;letter-spacing:8px;color:#059669;margin:12px 0">' + code + '</div>' +
      '<p style="color:#6b7280;font-size:13px">It works for 10 minutes. If you did not try to log in, ignore this email and change your password.</p>' +
      '</div>',
  });
  return { ok: true };
}

function verify_(user, code) {
  const cache = CacheService.getScriptCache();
  const fails = Number(cache.get('fail_' + user.uid) || 0);
  if (fails >= 5) return { ok: false, error: 'Too many wrong codes. Ask for a new code.' };
  const h = cache.get('otp_' + user.uid);
  if (!h || h !== hash_(code)) {
    cache.put('fail_' + user.uid, String(fails + 1), 600);
    return { ok: false, error: 'Wrong or expired code.' };
  }
  cache.remove('otp_' + user.uid);
  const headers = {
    Authorization: 'Bearer ' + ScriptApp.getOAuthToken(),
    'x-goog-user-project': PROJECT,
  };
  // The code proves the email belongs to them: mark it verified in Firebase.
  const a = UrlFetchApp.fetch('https://identitytoolkit.googleapis.com/v1/projects/' + PROJECT + '/accounts:update', {
    method: 'post', contentType: 'application/json', headers: headers,
    payload: JSON.stringify({ localId: user.uid, emailVerified: true }), muteHttpExceptions: true,
  });
  // Open access for HOURS_OPEN hours.
  const until = new Date(Date.now() + HOURS_OPEN * 3600 * 1000).toISOString();
  const f = UrlFetchApp.fetch(
    'https://firestore.googleapis.com/v1/projects/' + PROJECT + '/databases/(default)/documents/otp/' +
      encodeURIComponent(user.uid) + '?updateMask.fieldPaths=until&updateMask.fieldPaths=email',
    {
      method: 'patch', contentType: 'application/json', headers: headers, muteHttpExceptions: true,
      payload: JSON.stringify({ fields: { until: { timestampValue: until }, email: { stringValue: user.email } } }),
    });
  if (f.getResponseCode() !== 200) {
    return { ok: false, error: 'Could not open access: ' + f.getContentText().slice(0, 200) + ' / ' + a.getResponseCode() };
  }
  return { ok: true, until: until };
}

const APP_URL = 'https://app.sellorganise.online/';
const DOWNLOAD_URL = 'https://github.com/storeplexs-prog/sellorganise/releases/latest';
const APK_URL = DOWNLOAD_URL + '/download/SellOrganise.apk';
const PC_URL = DOWNLOAD_URL + '/download/SellOrganise-Setup.exe';
const OWNER = 'storeplexs@gmail.com';

function api_() {
  return { Authorization: 'Bearer ' + ScriptApp.getOAuthToken(), 'x-goog-user-project': PROJECT };
}

function box_(title, body) {
  return '<div style="font-family:Arial,sans-serif;max-width:460px;margin:auto;padding:24px;border:1px solid #e7e5e0;border-radius:16px">' +
    '<h2 style="margin:0 0 8px;color:#111827">SellOrganise</h2><h3 style="margin:0 0 12px;color:#111827">' + title + '</h3>' + body + '</div>';
}

function button_(url, text) {
  return '<p><a href="' + url + '" style="display:inline-block;background:#059669;color:#fff;padding:12px 20px;border-radius:10px;text-decoration:none;font-weight:700">' + text + '</a></p>';
}

/** Makes a Firebase "set password" link without Firebase sending its own email. */
function resetLink_(email) {
  const r = UrlFetchApp.fetch('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode', {
    method: 'post', contentType: 'application/json', headers: api_(), muteHttpExceptions: true,
    payload: JSON.stringify({ requestType: 'PASSWORD_RESET', email: email, returnOobLink: true, targetProjectId: PROJECT }),
  });
  if (r.getResponseCode() !== 200) return null;
  return JSON.parse(r.getContentText()).oobLink || null;
}

function isAdmin_(email) {
  if (email === OWNER) return true;
  const r = UrlFetchApp.fetch('https://firestore.googleapis.com/v1/projects/' + PROJECT +
    '/databases/(default)/documents/members/' + encodeURIComponent(email), { headers: api_(), muteHttpExceptions: true });
  if (r.getResponseCode() !== 200) return false;
  const f = JSON.parse(r.getContentText()).fields || {};
  return f.active && f.active.booleanValue === true && f.role && f.role.stringValue === 'Admin';
}

function appRow_(icon, title, sub, url, btn) {
  return '<table role="presentation" width="100%" style="border:1px solid #e7e5e0;border-radius:12px;margin:8px 0;border-collapse:separate"><tr>' +
    '<td style="padding:12px;font-size:24px;width:36px">' + icon + '</td>' +
    '<td style="padding:12px 4px"><div style="font-weight:700;color:#111827">' + title + '</div><div style="color:#6b7280;font-size:13px">' + sub + '</div></td>' +
    '<td style="padding:12px;text-align:right"><a href="' + url + '" style="background:#059669;color:#fff;padding:9px 14px;border-radius:9px;text-decoration:none;font-weight:700;font-size:14px">' + btn + '</a></td></tr></table>';
}

/** Admin added a member: send a welcome email with a set-password link. */
function invite_(user, req) {
  if (!isAdmin_(user.email)) return { ok: false, error: 'Only admins can invite.' };
  const email = String(req.email || '').trim().toLowerCase();
  const name = String(req.name || '').trim();
  const link = resetLink_(email);
  if (!link) return { ok: false, error: 'No login found for ' + email };
  mail_({
    to: email, name: 'SellOrganise', subject: 'You are added to SellOrganise',
    htmlBody: box_('Welcome' + (name ? ', ' + name : ''),
      '<p style="color:#374151">' + user.email + ' added you to the SellOrganise team.</p>' +
      '<p style="color:#111827;font-weight:700;margin:18px 0 4px">Step 1 &middot; Set your password</p>' +
      button_(link, 'Set password') +
      '<p style="color:#6b7280;font-size:13px;margin:0">Your login email: <b>' + email + '</b></p>' +
      '<p style="color:#111827;font-weight:700;margin:22px 0 4px">Step 2 &middot; Open the app (any one)</p>' +
      appRow_('&#127760;', 'Web app', 'Open in any browser, nothing to install', APP_URL, 'Open') +
      appRow_('&#128187;', 'PC app (Windows)', 'Download, run SellOrganise-Setup.exe', PC_URL, 'Download') +
      appRow_('&#128241;', 'Phone app (Android)', 'Download, open the APK, allow install', APK_URL, 'Download') +
      '<p style="color:#6b7280;font-size:13px;margin-top:18px">Step 3 &middot; Log in with your email and password. Each login sends a 6-digit code to this email. Apps update themselves with an "Update now" popup.</p>'),
  });
  return { ok: true };
}

/** Admin removes a member: deletes their Firebase login. */
function remove_(user, req) {
  if (!isAdmin_(user.email)) return { ok: false, error: 'Only admins can remove users.' };
  const email = String(req.email || '').trim().toLowerCase();
  if (!email || email === OWNER) return { ok: false, error: 'This login cannot be removed.' };
  if (email === user.email) return { ok: false, error: 'You cannot remove yourself.' };
  const l = UrlFetchApp.fetch('https://identitytoolkit.googleapis.com/v1/accounts:lookup', {
    method: 'post', contentType: 'application/json', headers: api_(), muteHttpExceptions: true,
    payload: JSON.stringify({ email: [email], targetProjectId: PROJECT }),
  });
  const u = l.getResponseCode() === 200 ? (JSON.parse(l.getContentText()).users || [])[0] : null;
  if (!u) return { ok: true, note: 'No login found' };
  const d = UrlFetchApp.fetch('https://identitytoolkit.googleapis.com/v1/accounts:delete', {
    method: 'post', contentType: 'application/json', headers: api_(), muteHttpExceptions: true,
    payload: JSON.stringify({ localId: u.localId, targetProjectId: PROJECT }),
  });
  if (d.getResponseCode() !== 200) return { ok: false, error: d.getContentText().slice(0, 200) };
  return { ok: true };
}

/** Forgot password: send the reset link from this account. */
function reset_(email) {
  if (!email) return { ok: false, error: 'Enter your email.' };
  const cache = CacheService.getScriptCache();
  const key = 'reset_' + hash_(email).slice(0, 40);
  const n = Number(cache.get(key) || 0);
  if (n >= 3) return { ok: false, error: 'Too many requests. Try again later.' };
  cache.put(key, String(n + 1), 3600);
  const link = resetLink_(email);
  if (link) {
    mail_({
      to: email, name: 'SellOrganise', subject: 'Reset your SellOrganise password',
      htmlBody: box_('Reset password', '<p style="color:#374151">Click to set a new password:</p>' + button_(link, 'Set new password') +
        '<p style="color:#6b7280;font-size:13px">If you did not ask for this, ignore this email.</p>'),
    });
  }
  // Same answer either way, so nobody can test which emails have logins.
  return { ok: true };
}

const FROM = 'support@sellorganise.online';

/** Sends from support@sellorganise.online when that Gmail alias is set up, else from this Gmail. */
function mail_(o) {
  const opts = { htmlBody: o.htmlBody, name: o.name || 'SellOrganise', replyTo: FROM };
  try {
    if (GmailApp.getAliases().indexOf(FROM) >= 0) opts.from = FROM;
  } catch (e) {}
  GmailApp.sendEmail(o.to, o.subject, 'Open this email in an app that shows HTML.', opts);
}

/** Run once from the editor to give the script permission (click Allow). */
function setup() {
  MailApp.getRemainingDailyQuota();
  GmailApp.getAliases();
  UrlFetchApp.fetch('https://www.google.com');
  ScriptApp.getOAuthToken();
}
