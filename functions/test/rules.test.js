const test = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const { doc, setDoc, getDoc, updateDoc } = require('firebase/firestore');

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-ezerfresh-rules',
    firestore: { rules: readFileSync(join(__dirname, '../../firestore.rules'), 'utf8') },
  });
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users/boss'), { role: 'admin' });
    await setDoc(doc(db, 'users/ann'), { role: 'customer' });
    await setDoc(doc(db, 'products/p'), { price: 3000 });
    await setDoc(doc(db, 'payments/pay'), { userId: 'ann', status: 'pending' });
  });
});
test.after(() => env.cleanup());

const as = (uid) => env.authenticatedContext(uid).firestore();

test('only admins change products', async () => {
  await assertFails(updateDoc(doc(as('ann'), 'products/p'), { price: 1 }));
  await assertSucceeds(updateDoc(doc(as('boss'), 'products/p'), { price: 3500 }));
});

test('older apps can place unpaid orders but cannot claim payment', async () => {
  const order = { userId: 'ann', status: 'Pending', totalAmount: 6000 };
  const db = as('ann');
  await assertSucceeds(setDoc(doc(db, 'orders/old-app'), order));
  await assertFails(setDoc(doc(db, 'orders/x'), { ...order, paymentStatus: 'paid' }));
  await assertFails(setDoc(doc(db, 'orders/x'), { ...order, paymentMethod: 'mobile_money' }));
});

test('payments are private and read-only', async () => {
  await assertSucceeds(getDoc(doc(as('ann'), 'payments/pay')));
  await assertFails(getDoc(doc(as('eve'), 'payments/pay')));
  await assertFails(updateDoc(doc(as('ann'), 'payments/pay'), { status: 'completed' }));
});
