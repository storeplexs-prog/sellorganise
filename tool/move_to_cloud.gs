/**
 * Run once from the Apps Script editor when moving to Cloud Functions: copies
 * the Script Properties (marketplace keys, sync marks) into the database, at a
 * path the app cannot read. Nothing is shown or logged, and the properties
 * stay here too, so going back needs no typing.
 */
function moveToCloud() {
  const all = PropertiesService.getScriptProperties().getProperties();
  const fields = {};
  Object.keys(all).forEach(function (k) { fields[k] = { stringValue: all[k] }; });
  const r = UrlFetchApp.fetch('https://firestore.googleapis.com/v1/projects/sellorganise-6878f' +
    '/databases/(default)/documents/_server/state/private/props', {
    method: 'patch', contentType: 'application/json', muteHttpExceptions: true,
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken(), 'x-goog-user-project': 'sellorganise-6878f' },
    payload: JSON.stringify({ fields: fields }),
  });
  console.log(r.getResponseCode() === 200 ? 'Copied ' + Object.keys(all).length + ' settings.'
    : 'Not copied: ' + r.getResponseCode());
}
