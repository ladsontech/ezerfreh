// Runs against the Firestore emulator: `npm test`.
const test = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const admin = require('firebase-admin');
const { createAccounts } = require('../account');
const { createPayments } = require('../payments');

admin.initializeApp({ projectId: 'demo-ezerfresh-accounts' });
const db = admin.firestore();
const removedLogins = [];
const accounts = createAccounts({
  db,
  auth: { deleteUser: async (uid) => removedLogins.push(uid) },
});
const get = async (path) => (await db.doc(path).get()).data();
const now = admin.firestore.Timestamp.now();

test.before(() => db.doc('products/tomato').set({ name: 'Tomatoes', price: 3000 }));
test.after(() => admin.app().delete());

const details = (uid) => ({
  userId: uid,
  customerName: 'Sample Person',
  customerPhone: '0772123456',
  customerEmail: 'person@example.test',
  address: 'Plot 1',
  apartmentSuite: 'Blue gate',
  latitude: 0.3,
  longitude: 32.5,
  totalAmount: 6000,
});

async function person(role = 'customer') {
  const uid = randomUUID();
  await db.doc(`users/${uid}`).set({ name: 'Sample Person', contact: '0772123456', role });
  await db.doc(`users/${uid}/fcmTokens/t`).set({ token: 't' });
  await db.doc(`paymentLimits/${uid}`).set({ attempts: [1] });
  return uid;
}

const addOrder = async (uid, fields) => {
  const id = randomUUID();
  await db.doc(`orders/${id}`).set({ ...details(uid), createdAt: now, ...fields });
  return id;
};
const addPayment = (id, uid, status) =>
  db.doc(`payments/${id}`).set({ userId: uid, phone: '+256772123456', status, amount: 6000, order: details(uid) });

function assertAnonymous(record, uid) {
  const raw = JSON.stringify(record);
  for (const secret of [uid, 'Sample Person', '772123456', 'person@example', 'Plot 1', 'Blue gate', '32.5']) {
    assert.ok(!raw.includes(secret), `still contains ${secret}`);
  }
}

test('deletes the account and keeps finished sales without the customer', async () => {
  const uid = await person();
  const other = await addOrder('someone-else', { status: 'Completed' });
  const done = await addOrder(uid, { status: 'Completed' });
  const forgotten = await addOrder(uid, {
    status: 'Pending',
    createdAt: admin.firestore.Timestamp.fromMillis(Date.now() - 60 * 86400000),
  });
  await addPayment(done, uid, 'completed');
  const failed = randomUUID();
  await addPayment(failed, uid, 'failed');

  await accounts.remove(uid);

  assert.ok(removedLogins.includes(uid));
  assert.equal(await get(`users/${uid}`), undefined);
  assert.equal(await get(`users/${uid}/fcmTokens/t`), undefined);
  assert.equal(await get(`paymentLimits/${uid}`), undefined);
  for (const path of [`orders/${done}`, `orders/${forgotten}`, `payments/${done}`, `payments/${failed}`]) {
    assertAnonymous(await get(path), uid);
  }
  assert.equal((await get(`orders/${done}`)).totalAmount, 6000);
  assert.equal((await get(`orders/${other}`)).customerName, 'Sample Person');
});

test('an order on its way keeps its address until it is delivered', async () => {
  const uid = await person();
  const id = await addOrder(uid, { status: 'On the Way' });
  await addPayment(id, uid, 'completed');
  await accounts.remove(uid);
  assert.equal((await get(`orders/${id}`)).address, 'Plot 1');

  await accounts.onOrderUpdated(id, await get(`orders/${id}`));
  assert.equal((await get(`orders/${id}`)).address, 'Plot 1');

  await db.doc(`orders/${id}`).update({ status: 'Completed' });
  await accounts.onOrderUpdated(id, await get(`orders/${id}`));
  assertAnonymous(await get(`orders/${id}`), uid);
  assertAnonymous(await get(`payments/${id}`), uid);
});

test('a payment still open is cleaned up when it ends', async () => {
  const uid = await person();
  const [failing, paying] = [randomUUID(), randomUUID()];
  const marz = { [failing]: 'failed', [paying]: 'completed' };
  const payments = createPayments({
    db,
    client: () => ({
      getCollection: async (id) => ({
        data: { transaction: { uuid: id, reference: id, status: marz[id] }, collection: { amount: { raw: 6000 } } },
      }),
    }),
    onReview: async () => {},
  });
  for (const id of [failing, paying]) {
    await addPayment(id, uid, 'pending');
    await db.doc(`payments/${id}`).update({ marzpayUuid: id });
  }
  await accounts.remove(uid);
  assert.equal((await get(`payments/${paying}`)).order.address, 'Plot 1');

  await payments.reconcile();
  assertAnonymous({ ...(await get(`payments/${failing}`)) }, uid);
  const order = await get(`orders/${paying}`);
  assert.equal(order.address, 'Plot 1');
  assert.equal(order.customerDeleted, true);
});

test('staff cannot delete themselves', async () => {
  for (const role of ['admin', 'Rider']) {
    const uid = await person(role);
    await assert.rejects(accounts.remove(uid), /staff account/);
    assert.ok(await get(`users/${uid}`));
    assert.ok(!removedLogins.includes(uid));
  }
});

test('a cash order is priced by the server and placed once', async () => {
  const payments = createPayments({ db, client: () => assert.fail('no MarzPay for cash') });
  const uid = await person();
  const input = {
    orderId: randomUUID(),
    items: [{ productId: 'tomato', quantity: 2 }],
    expectedTotal: 6000,
    delivery: { address: 'Plot 1', latitude: 0.3, longitude: 32.5 },
  };
  await assert.rejects(payments.placeCashOrder(uid, { ...input, expectedTotal: 5 }), /Prices have changed/);
  await payments.placeCashOrder(uid, input);
  await db.doc('products/tomato').update({ price: 4000 });
  await payments.placeCashOrder(uid, input);
  await db.doc('products/tomato').update({ price: 3000 });

  const order = await get(`orders/${input.orderId}`);
  assert.equal(order.totalAmount, 6000);
  assert.equal(order.status, 'Pending');
  assert.equal(order.paymentMethod, 'cash_on_delivery');
  assert.equal(order.paymentStatus, undefined);
  await assert.rejects(payments.placeCashOrder(await person(), input), /another account/);

  await db.doc(`users/${uid}`).update({ contact: '' });
  await assert.rejects(
    payments.placeCashOrder(uid, { ...input, orderId: randomUUID() }),
    /phone number/,
  );
});
