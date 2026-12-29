/**
 * SellOrganise login codes (OTP) - Google Apps Script web app.
 * Runs as sellorganise@gmail.com (Editor on the Firebase project).
 * All SellOrganise emails (login codes, welcome links, password resets)
 * go out from this account.
 * - action "send":   emails a 6-digit code to the signed-in user.
 * - action "verify": checks the code, marks the email verified in Firebase,
 *                    and opens access for 7 days (otp/{uid}.until).
 * The app sends the user's Firebase ID token, so only real signed-in users
 * can ask for a code, and only for their own email.
 */
const PROJECT = 'sellorganise-6878f';
const HOURS_OPEN = 168; // 7 days, as long as a login lasts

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
    if (req.action === 'notify') return out_(notify_(user, req));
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
    subject: code + ' is your SellOrganise login code',
    text: 'Your SellOrganise login code is ' + code + '. It works for 10 minutes. ' +
      'If you did not try to log in, reset your password.',
    htmlBody: page_('Your login code is ' + code + '. It works for 10 minutes.', 'Verify your login',
      p_('Enter this code to finish signing in to <b>' + esc_(user.email) + '</b>.') +
      '<div style="background:' + SOFT + ';border:1px dashed #A5A0FF;border-radius:14px;padding:22px;text-align:center;font-size:36px;font-weight:700;letter-spacing:12px;color:' + BRAND + ';margin:22px 0">' + code + '</div>' +
      p_('The code works for 10 minutes. Never share it with anyone. SellOrganise will not ask you for it by phone or message.') +
      note_('Did not try to log in? Someone may know your password. Reset it from the login screen.')),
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

function esc_(s) {
  return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

const LOGO_URL = 'https://sellorganise.online/logo.png';
const INK = '#1A1B3A', BRAND = '#4B3FD1', SOFT = '#F1F0FF', TEXT = '#3D3F5C', MUTED = '#7A7C99', LINE = '#E7E6F5';
const FONT = "font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif";

const LABELS_URL = 'https://app.sellorganise.online/?page=Label%20Generation';

/** The small word above the title: what kind of email this is. */
function kind_(title) {
  if (/login|password/i.test(title)) return 'Account security';
  if (/welcome/i.test(title)) return 'Your team';
  if (/process/i.test(title)) return 'Order processing';
  if (/enquiry/i.test(title)) return 'Website';
  return 'Notification';
}

function footLink_(url, text) {
  return '<a href="' + url + '" style="color:#C9C6FF;text-decoration:none;font-weight:700">' + text + '</a>';
}

/** One layout for every email: logo bar, white card, dark footer. */
function page_(preview, title, body) {
  return '<div style="display:none;max-height:0;overflow:hidden">' + esc_(preview) + '</div>' +
    '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#EDEDF7;' + FONT + '"><tr><td align="center" style="padding:40px 12px">' +
    '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;box-shadow:0 18px 44px rgba(26,27,58,.14);border-radius:24px">' +
    '<tr><td bgcolor="' + INK + '" style="background:' + INK + ';background-image:linear-gradient(135deg,#1A1B3A 0%,#2C2A66 60%,#4B3FD1 100%);padding:30px 40px;border-radius:24px 24px 0 0">' +
    '<table role="presentation" cellpadding="0" cellspacing="0"><tr>' +
    '<td style="padding-right:15px"><img src="' + LOGO_URL + '" width="52" height="52" alt="SellOrganise" style="display:block;border:0;border-radius:13px"></td>' +
    '<td style="' + FONT + '"><div style="color:#ffffff;font-size:22px;font-weight:700;letter-spacing:.3px">SellOrganise</div>' +
    '<div style="color:#C9C6FF;font-size:12px;margin-top:3px">Every seller account in one place</div></td></tr></table></td></tr>' +
    '<tr><td style="background:#ffffff;padding:38px 40px 34px">' +
    '<span style="display:inline-block;background:' + SOFT + ';color:' + BRAND + ';font-size:12px;font-weight:700;padding:6px 14px;border-radius:999px">' + kind_(title) + '</span>' +
    '<h1 style="margin:16px 0 18px;font-size:27px;line-height:1.28;color:' + INK + ';font-weight:700;letter-spacing:-.3px">' + esc_(title) + '</h1>' + body +
    '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-top:32px;border-top:1px solid ' + LINE + '"><tr><td style="padding-top:20px;font-size:14px;line-height:1.6;color:' + MUTED + '">' +
    'Regards,<br><b style="color:' + INK + ';font-size:15px">Team SellOrganise</b></td></tr></table></td></tr>' +
    '<tr><td bgcolor="' + INK + '" style="background:' + INK + ';border-radius:0 0 24px 24px;padding:24px 40px;font-size:12px;line-height:1.9;color:#9D9BC4">' +
    footLink_('https://sellorganise.online/', 'sellorganise.online') + ' &nbsp;&nbsp; ' + footLink_('mailto:' + FROM, FROM) + '<br>' +
    'This is an automatic email about your SellOrganise account.</td></tr></table></td></tr></table>';
}

function p_(html) {
  return '<p style="margin:0 0 13px;font-size:15px;line-height:1.65;color:' + TEXT + '">' + html + '</p>';
}

function note_(html) {
  return '<p style="margin:22px 0 0;padding:13px 16px;background:#FFF5F1;border-left:3px solid #FF6B4A;border-radius:0 10px 10px 0;font-size:13px;line-height:1.6;color:#8A3A26">' + html + '</p>';
}

function button_(url, text) {
  return '<table role="presentation" cellpadding="0" cellspacing="0" style="margin:22px 0"><tr><td style="background:' + BRAND + ';border-radius:999px">' +
    '<a href="' + url + '" style="display:inline-block;padding:14px 30px;color:#ffffff;text-decoration:none;font-size:15px;font-weight:700">' + text + '</a></td></tr></table>';
}

/** Big numbers side by side. */
function stats_(list) {
  return '<table role="presentation" width="100%" cellpadding="0" cellspacing="6" style="margin:18px -6px"><tr>' +
    list.map(function (s) {
      return '<td width="' + Math.floor(100 / list.length) + '%" align="center" style="background:' + SOFT + ';border-radius:14px;padding:18px 6px">' +
        '<div style="font-size:30px;font-weight:700;color:' + BRAND + '">' + esc_(s[0]) + '</div>' +
        '<div style="font-size:12px;color:' + MUTED + ';margin-top:2px">' + esc_(s[1]) + '</div></td>';
    }).join('') + '</tr></table>';
}

/** A plain summary as a table: "name: value" lines in two columns. */
function lines_(text) {
  const rows = String(text).split('\n').filter(function (l) { return l.trim(); }).map(function (l) {
    const m = l.match(/^([A-Za-z ]{2,20}):\s*(.*)$/);
    const cell = 'padding:11px 14px;border-bottom:1px solid ' + LINE + ';font-size:14px;line-height:1.5;';
    return m
      ? '<tr><td width="32%" valign="top" style="' + cell + 'color:' + MUTED + ';text-transform:capitalize">' + esc_(m[1]) + '</td>' +
        '<td style="' + cell + 'color:' + INK + '">' + esc_(m[2] || '-') + '</td></tr>'
      : '<tr><td colspan="2" style="' + cell + 'color:' + INK + '">' + esc_(l) + '</td></tr>';
  }).join('');
  return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid ' + LINE + ';border-radius:12px;border-collapse:separate;overflow:hidden">' + rows + '</table>';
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

// Same list as grantParts in lib/team.dart: off until an Admin gives it.
const GRANTS = ['Channels', 'Listings', 'Cancel orders', 'Business details',
  'Backup & restore', 'Clear data'];

/** Whether this member may use any one of these parts of the app. */
function may_(email, parts) {
  if (email === OWNER) return true;
  const r = UrlFetchApp.fetch('https://firestore.googleapis.com/v1/projects/' + PROJECT +
    '/databases/(default)/documents/members/' + encodeURIComponent(email), { headers: api_(), muteHttpExceptions: true });
  if (r.getResponseCode() !== 200) return false;
  const f = JSON.parse(r.getContentText()).fields || {};
  if (!f.active || f.active.booleanValue !== true) return false;
  if (f.role && f.role.stringValue === 'Admin') return true;
  // No list of parts yet = every ordinary part, and none of the granted ones.
  if (!f.parts || !f.parts.arrayValue) {
    return parts.some(function (p) { return GRANTS.indexOf(p) < 0; });
  }
  const have = (f.parts.arrayValue.values || []).map(function (v) { return v.stringValue; });
  return parts.some(function (p) { return have.indexOf(p) >= 0; });
}

function appRow_(title, sub, url, btn) {
  return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid ' + LINE + ';border-radius:12px;margin:9px 0;border-collapse:separate"><tr>' +
    '<td style="padding:13px 16px"><div style="font-size:14px;font-weight:700;color:' + INK + '">' + title + '</div><div style="font-size:12px;color:' + MUTED + '">' + sub + '</div></td>' +
    '<td align="right" style="padding:13px 16px"><a href="' + url + '" style="font-size:14px;font-weight:700;color:' + BRAND + ';text-decoration:none">' + btn + ' &rarr;</a></td></tr></table>';
}

function step_(text) {
  return '<p style="margin:26px 0 9px;font-size:15px;font-weight:700;color:' + INK + '">' + text + '</p>';
}

/** Admin added a member: send a welcome email with a set-password link. */
function invite_(user, req) {
  if (!isAdmin_(user.email)) return { ok: false, error: 'Only admins can invite.' };
  const email = String(req.email || '').trim().toLowerCase();
  const name = String(req.name || '').trim();
  const link = resetLink_(email);
  if (!link) return { ok: false, error: 'No login found for ' + email };
  mail_({
    to: email,
    subject: 'Welcome to SellOrganise: set up your login',
    text: 'Welcome to SellOrganise. You have been added to the team. Set your password: ' + link +
      '\nThen open ' + APP_URL,
    htmlBody: page_('Set your password to start using SellOrganise.', 'Welcome' + (name ? ', ' + name : ' to SellOrganise'),
      p_('You have been added to the SellOrganise team. You can now work on orders, packing, returns and stock.') +
      step_('1. Set your password') +
      button_(link, 'Set my password') +
      p_('Your login email is <b>' + esc_(email) + '</b>.') +
      step_('2. Open the app') +
      appRow_('Web app', 'Any browser, nothing to install', APP_URL, 'Open') +
      appRow_('Windows PC', 'SellOrganise-Setup.exe', PC_URL, 'Download') +
      appRow_('Android phone', 'SellOrganise.apk, allow install when asked', APK_URL, 'Download') +
      step_('3. Sign in') +
      p_('Use your email and password. We then email you a 6-digit code to confirm it is you.') +
      note_('The password link can be used once and expires. If it does not work, tap "Forgot password" on the login screen.')),
  });
  return { ok: true };
}

/** Summary of a scheduled run, only to people who are in the team. */
function notify_(user, req) {
  if (!isAdmin_(user.email)) return { ok: false, error: 'Only admins can send this.' };
  const sent = String(req.emails || '').toLowerCase().split(/[\s,;]+/).filter(String).slice(0, 5)
    .filter(function (email) {
      if (email === OWNER) return true;
      const r = UrlFetchApp.fetch('https://firestore.googleapis.com/v1/projects/' + PROJECT +
        '/databases/(default)/documents/members/' + encodeURIComponent(email),
        { headers: api_(), muteHttpExceptions: true });
      return r.getResponseCode() === 200;
    });
  const text = 'The ' + String(req.time || '').slice(0, 5) + ' schedule ran. ' +
    Number(req.processed || 0) + ' order lines processed, ' + Number(req.held || 0) + ' held.';
  sent.forEach(function (email) {
    mail_({ to: email, subject: 'SellOrganise: scheduled processing done', text: text,
      htmlBody: page_(text, 'Scheduled processing done',
        p_('Your <b>' + esc_(String(req.time || '').slice(0, 5)) + '</b> schedule has run.') +
        stats_([[Number(req.processed || 0), 'Order lines processed'], [Number(req.held || 0), 'Held']]) +
        button_(LABELS_URL, 'Download labels')) });
  });
  return { ok: true, sent: sent.length };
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
      to: email,
      subject: 'Reset your SellOrganise password',
      text: 'Set a new SellOrganise password: ' + link + '\nIf you did not ask for this, ignore this email.',
      htmlBody: page_('Use this link to set a new password.', 'Reset your password',
        p_('We received a request to reset the password for <b>' + esc_(email) + '</b>.') +
        button_(link, 'Set a new password') +
        p_('The link can be used once and expires.') +
        note_('Did not ask for this? Ignore this email. Your password stays the same.')),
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
  GmailApp.sendEmail(o.to, o.subject, o.text || 'Open this email in an app that shows HTML.', opts);
}

/** Run once from the editor to give the script permission (click Allow). */
function setup() {
  MailApp.getRemainingDailyQuota();
  GmailApp.getAliases();
  UrlFetchApp.fetch('https://www.google.com');
  ScriptApp.getOAuthToken();
}
