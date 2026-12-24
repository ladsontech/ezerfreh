const test = require('node:test');
const assert = require('node:assert/strict');
const { normalizeUgandanPhone, normalizeStatus, parseWebhook } = require('../marzpay');

const uuid = '11111111-1111-4111-8111-111111111111';
const reference = '22222222-2222-4222-8222-222222222222';

test('normalizes Ugandan phone numbers', () => {
  for (const input of ['0772123456', '772123456', '256772123456', '+256 772-123 456']) {
    assert.equal(normalizeUgandanPhone(input), '+256772123456');
  }
  for (const input of ['', null, '0312123456', '07721234567', '+254712345678']) {
    assert.equal(normalizeUgandanPhone(input), null);
  }
});

test('treats unknown statuses as pending', () => {
  assert.equal(normalizeStatus('successful'), 'completed');
  assert.equal(normalizeStatus('cancelled'), 'failed');
  assert.equal(normalizeStatus('something-new'), 'pending');
  assert.equal(normalizeStatus(undefined), 'pending');
});

test('reads direct and dashboard-wrapped webhooks', () => {
  const event = { event_type: 'collection.completed', transaction: { uuid, reference } };
  assert.deepEqual(parseWebhook(event), { uuid, reference });
  assert.deepEqual(parseWebhook({ webhook_id: 1, data: event }), { uuid, reference });
  assert.equal(parseWebhook({ transaction: { uuid: '../balance', reference } }), null);
  assert.equal(parseWebhook(undefined), null);
});
