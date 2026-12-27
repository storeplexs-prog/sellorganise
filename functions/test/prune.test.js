'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { expired } = require('../lib/prune');

test('Amazon labels go after 30 days, others after 60', () => {
  const now = Date.now(), at = (days) => now - days * 86400000;
  assert.ok(expired({ at: at(31), platform: 'Amazon' }, now));
  assert.ok(!expired({ at: at(29), platform: 'Amazon' }, now));
  assert.ok(!expired({ at: at(59), platform: 'Meesho' }, now));
  assert.ok(expired({ at: at(61), platform: 'Flipkart' }, now));
  assert.ok(!expired({ platform: 'Amazon' }, now));
});
