// Deletes saved labels past their keeping time, even if no one opens the app.
// Same limits as lib/label_store.dart.
'use strict';
const DAY = 24 * 60 * 60 * 1000;
const KEEP = 60, AMAZON = 30;

const expired = (label, now) =>
  Number(label.at) > 0 &&
  now - Number(label.at) > (label.platform === 'Amazon' ? AMAZON : KEEP) * DAY;

async function prune(db, now) {
  // Only the two fields needed, so buyer details are never read here.
  const got = await db.collection('labels')
    .where('at', '<', now - AMAZON * DAY).select('at', 'platform').get();
  let gone = 0;
  for (const d of got.docs) {
    if (!expired(d.data(), now)) continue;
    await d.ref.delete();
    gone++;
  }
  return gone;
}

module.exports = { prune, expired };
