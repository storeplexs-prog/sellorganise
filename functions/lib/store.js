// Where the cloud sync keeps what Apps Script kept in Script Properties and
// CacheService. The paths are four parts deep, which no rule in
// firestore.rules matches, so the app and its users cannot read them.
'use strict';
const crypto = require('crypto');

const ROOT = '_server/state';
const SHARDS = 16;
const LEASE_MS = 10 * 60000; // longer than a function may run

function store(db, FieldValue) {
  const owner = crypto.randomUUID();
  const propsRef = db.doc(ROOT + '/private/props');
  const lockRef = db.doc(ROOT + '/private/lock');
  const shard = (i) => db.doc(ROOT + '/cache/' + i);
  const shardOf = (key) => crypto.createHash('sha1').update(key).digest()[0] % SHARDS;

  return {
    async load() {
      const refs = [propsRef];
      for (let i = 0; i < SHARDS; i++) refs.push(shard(i));
      const [p, ...shards] = await db.getAll(...refs);
      const cache = {};
      const now = Date.now();
      shards.forEach((s) => Object.entries(s.data() || {}).forEach(([k, v]) => {
        if (v.until > now) cache[k] = v;
      }));
      return { props: p.data() || {}, cache };
    },

    async save(changed) {
      const batch = db.batch();
      const fields = (o) => Object.fromEntries(Object.entries(o)
        .map(([k, v]) => [k, v === null ? FieldValue.delete() : v]));
      if (Object.keys(changed.props).length) {
        batch.set(propsRef, fields(changed.props), { merge: true });
      }
      const parts = {};
      Object.entries(changed.cache).forEach(([k, v]) => {
        (parts[shardOf(k)] = parts[shardOf(k)] || {})[k] = v;
      });
      Object.entries(parts).forEach(([i, o]) => batch.set(shard(i), fields(o), { merge: true }));
      await batch.commit();
    },

    async lock(waitMs) {
      const end = Date.now() + waitMs;
      for (;;) {
        const got = await db.runTransaction(async (t) => {
          const d = (await t.get(lockRef)).data();
          if (d && d.until > Date.now() && d.owner !== owner) return false;
          t.set(lockRef, { owner, until: Date.now() + LEASE_MS });
          return true;
        });
        if (got || Date.now() >= end) return got;
        await new Promise((r) => setTimeout(r, 200));
      }
    },

    async unlock() {
      await db.runTransaction(async (t) => {
        const d = (await t.get(lockRef)).data();
        if (d && d.owner === owner) t.delete(lockRef);
      });
    },

    /** For Apps Script to send; the same private place as the rest. */
    async mail(message) {
      await db.collection(ROOT + '/outbox').add(message);
    },

    /** Off until the keys have been moved over and Apps Script is stopped. */
    async on() {
      const d = (await db.doc(ROOT + '/private/switch').get()).data();
      return Boolean(d && d.on === true);
    },
  };
}

module.exports = { store, SHARDS };
