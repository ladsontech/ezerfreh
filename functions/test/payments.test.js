// Runs against the Firestore emulator and a fake MarzPay server: `npm test`.
const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { randomUUID } = require('node:crypto');
const admin = require('firebase-admin');
const { createMarzPayClient } = require('../marzpay');
const { createPayments } = require('../payments');

admin.initializeApp({ projectId: 'demo-ezerfresh' });
const db = admin.firestore();

const marzpay = { collections: new Map(), requests: [], failWith: null };
const reviews = [];
let server;
let payments;

test.before(async () => {
  server = http.createServer(async (request, response) => {
    let raw = '';
    for await (const chunk of request) raw += chunk;
    const send = (status, body) => {
      response.writeHead(status, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify(body));
    };
    if (request.method === 'POST') {
      const body = JSON.parse(raw);
      marzpay.requests.push({ body, authorization: request.headers.authorization });
      if (marzpay.failWith) return send(marzpay.failWith, { status: 'error', message: 'no' });
      const uuid = randomUUID();
      const collection = {
        status: 'success',
        data: {
          transaction: { uuid, reference: body.reference, status: 'processing' },
          collection: { amount: { raw: body.amount, currency: 'UGX' } },
        },
      };
      marzpay.collections.set(uuid, collection);
      return send(200, collection);
    }
    const found = marzpay.collections.get(request.url.split('/').pop());
    return found ? send(200, found) : send(404, { status: 'error', message: 'not found' });
  });
  await new Promise((resolve) => server.listen(0, resolve));
  payments = createPayments({
    db,
    client: () =>
      createMarzPayClient({
        apiKey: 'key',
        apiSecret: 'secret',
        baseUrl: `http://127.0.0.1:${server.address().port}`,
      }),
    callbackUrl: 'https://example.test/webhook',
    onReview: async (id) => reviews.push(id),
  });
  await db.doc('products/tomato').set({ name: 'Tomatoes', price: 3000 });
});

test.after(async () => {
  server.close();
  await admin.app().delete();
});

test.beforeEach(() => {
  marzpay.failWith = null;
  marzpay.requests.length = 0;
});

async function customer() {
  const uid = randomUUID();
  await db.doc(`users/${uid}`).set({ name: 'Test', contact: '0772123456', email: 't@example.test' });
  return uid;
}

function checkout(overrides = {}) {
  return {
    paymentId: randomUUID(),
    phone: '0772123456',
    items: [{ productId: 'tomato', quantity: 2 }],
    expectedTotal: 6000,
    delivery: { address: 'Kampala Rd', latitude: 0.3, longitude: 32.5 },
    ...overrides,
  };
}

const get = async (path) => (await db.doc(path).get()).data();
const orderOf = (input) => get(`orders/${input.paymentId}`);
const paymentOf = (input) => get(`payments/${input.paymentId}`);

/** Changes what MarzPay reports and returns the webhook it would send. */
async function marzpayReports(input, status, change = () => {}) {
  const [uuid, collection] = [...marzpay.collections].find(
    ([, value]) => value.data.transaction.reference === input.paymentId,
  );
  collection.data.transaction.status = status;
  change(collection);
  return { event_type: `collection.${status}`, transaction: { uuid, reference: input.paymentId } };
}

test('charges the database price and creates one paid order', async () => {
  const uid = await customer();
  const input = checkout();
  const result = await payments.start(uid, input);
  assert.equal(result.status, 'pending');
  assert.equal(await orderOf(input), undefined);
  const { body, authorization } = marzpay.requests[0];
  assert.equal(body.amount, 6000);
  assert.equal(body.phone_number, '+256772123456');
  assert.equal(body.reference, input.paymentId);
  assert.equal(authorization, `Basic ${Buffer.from('key:secret').toString('base64')}`);

  const webhook = await marzpayReports(input, 'completed');
  const codes = await Promise.all([1, 2, 3].map(() => payments.handleWebhook(webhook)));
  assert.deepEqual(codes, [200, 200, 200]);
  const order = await orderOf(input);
  assert.equal(order.paymentStatus, 'paid');
  assert.equal(order.status, 'Pending');
  assert.equal(order.totalAmount, 6000);
  assert.equal(order.userId, uid);
  assert.equal((await paymentOf(input)).status, 'completed');
});

test('ignores a forged webhook', async () => {
  const input = checkout();
  await payments.start(await customer(), input);
  const forged = await marzpayReports(input, 'processing');
  await payments.handleWebhook({ ...forged, event_type: 'collection.completed' });
  assert.equal(await orderOf(input), undefined);
});

test('a different paid transaction cannot settle a payment', async () => {
  const uid = await customer();
  const paid = checkout();
  await payments.start(uid, paid);
  const webhook = await marzpayReports(paid, 'completed');
  // Saved without a MarzPay uuid, as after a timeout.
  marzpay.failWith = 503;
  const target = checkout();
  assert.equal((await payments.start(uid, target)).status, 'pending');
  await payments.handleWebhook({
    transaction: { uuid: webhook.transaction.uuid, reference: target.paymentId },
  });
  assert.equal(await orderOf(target), undefined);
});

test('refuses changed prices, bad carts and bad phones without charging', async () => {
  const uid = await customer();
  const bad = [
    { expectedTotal: 5 },
    { items: [] },
    { items: [{ productId: 'tomato', quantity: -1 }] },
    { items: [{ productId: 'missing', quantity: 1 }] },
    { phone: '123' },
    { delivery: {} },
  ];
  for (const overrides of bad) {
    await assert.rejects(payments.start(uid, checkout(overrides)));
  }
  assert.equal(marzpay.requests.length, 0);
});

test('repeating a request does not prompt twice', async () => {
  const uid = await customer();
  const input = checkout();
  await payments.start(uid, input);
  await payments.start(uid, input);
  assert.equal(marzpay.requests.length, 1);
  await assert.rejects(payments.start(await customer(), input), { code: 'permission-denied' });
});

test('limits repeated attempts', async () => {
  const uid = await customer();
  for (let i = 0; i < 5; i++) await payments.start(uid, checkout());
  await assert.rejects(payments.start(uid, checkout()), { code: 'resource-exhausted' });
});

test('a rejected collection fails, an unclear one stays pending', async () => {
  const uid = await customer();
  marzpay.failWith = 422;
  const rejected = checkout();
  await assert.rejects(payments.start(uid, rejected), { code: 'aborted' });
  assert.equal((await paymentOf(rejected)).status, 'failed');
  marzpay.failWith = 503;
  assert.equal((await payments.start(uid, checkout())).status, 'pending');
});

test('a failed payment creates no order, a late success still does', async () => {
  const input = checkout();
  await payments.start(await customer(), input);
  await payments.handleWebhook(await marzpayReports(input, 'failed'));
  assert.equal((await paymentOf(input)).status, 'failed');
  assert.equal(await orderOf(input), undefined);
  await payments.handleWebhook(await marzpayReports(input, 'completed'));
  assert.equal((await orderOf(input)).paymentStatus, 'paid');
});

test('underpayment is held for review', async () => {
  const input = checkout();
  await payments.start(await customer(), input);
  const webhook = await marzpayReports(input, 'completed', (c) => {
    c.data.collection.amount.raw = 500;
  });
  await payments.handleWebhook(webhook);
  await payments.handleWebhook(webhook);
  assert.equal(await orderOf(input), undefined);
  assert.equal((await paymentOf(input)).status, 'review');
  assert.equal(reviews.filter((id) => id === input.paymentId).length, 1);
});

test('sandbox payments are never marked paid', async () => {
  const input = checkout();
  await payments.start(await customer(), input);
  await payments.handleWebhook(
    await marzpayReports(input, 'completed', (c) => {
      c.data.metadata = { sandbox_mode: true };
    }),
  );
  assert.equal((await orderOf(input)).paymentStatus, 'test');
});

test('checkPayment and reconcile recover missed webhooks', async () => {
  const uid = await customer();
  const first = checkout();
  await payments.start(uid, first);
  await marzpayReports(first, 'successful');
  await assert.rejects(payments.check('someone-else', first), { code: 'not-found' });
  assert.equal((await payments.check(uid, first)).status, 'completed');

  const second = checkout();
  const abandoned = checkout();
  await payments.start(uid, second);
  await payments.start(uid, abandoned);
  await marzpayReports(second, 'completed');
  await payments.reconcile();
  assert.equal((await orderOf(second)).paymentStatus, 'paid');
  assert.equal((await paymentOf(abandoned)).status, 'pending');
  await payments.reconcile(Date.now() + 25 * 60 * 60 * 1000);
  assert.equal((await paymentOf(abandoned)).status, 'expired');
});
