// Permanent account deletion.
//
// The login, profile and notification tokens go straight away. The shop keeps
// its order and payment records, but without anything that identifies the
// customer. An order that is still being delivered (or paid for) keeps the
// details the rider needs, marked `customerDeleted`, and loses them as soon as
// it is finished.

const { HttpsError } = require('firebase-functions/v2/https');

const DELETED = 'deleted';
const FINISHED = ['Completed', 'Cancelled'];
// Nobody is still delivering an order this old; it was simply never closed.
const STALE_AFTER_MS = 30 * 24 * 60 * 60 * 1000;

const anonymousDetails = {
  userId: DELETED,
  customerDeleted: true,
  customerName: 'Deleted customer',
  customerPhone: '',
  customerEmail: '',
  address: '',
  apartmentSuite: '',
  latitude: null,
  longitude: null,
};

/** Update for a payment, which holds a copy of the order it pays for. */
const anonymousPayment = {
  userId: DELETED,
  phone: '',
  ...Object.fromEntries(
    Object.entries(anonymousDetails).map(([key, value]) => [`order.${key}`, value]),
  ),
};

function createAccounts({ db, auth }) {
  const orders = db.collection('orders');
  const payments = db.collection('payments');

  async function remove(uid) {
    const profile = db.collection('users').doc(uid);
    const role = String((await profile.get()).get('role') ?? '').trim().toLowerCase();
    if (role === 'admin' || role === 'rider') {
      throw new HttpsError(
        'failed-precondition',
        'This is a staff account. Ask a manager to change you to Customer under People first.',
      );
    }

    // The login goes last: if anything before it fails, the customer can still
    // sign in and try again.
    const [ownOrders, ownPayments] = await Promise.all([
      orders.where('userId', '==', uid).get(),
      payments.where('userId', '==', uid).get(),
    ]);
    await inBatches(ownOrders.docs, (order) => releaseOrder(order.id));
    await inBatches(ownPayments.docs, (payment) => releasePayment(payment.id));
    await db.collection('paymentLimits').doc(uid).delete();
    await db.recursiveDelete(profile);
    try {
      await auth.deleteUser(uid);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') throw error;
    }
    return { deleted: true };
  }

  /**
   * Removes the customer from an order, or marks it for later when it is still
   * under way. Transactions keep this right if staff finish it meanwhile.
   */
  function releaseOrder(orderId, now = Date.now()) {
    const ref = orders.doc(orderId);
    const paymentRef = payments.doc(orderId);
    return db.runTransaction(async (tx) => {
      const [order, payment] = await tx.getAll(ref, paymentRef);
      if (!order.exists) return;
      const age = now - (order.get('createdAt')?.toMillis?.() ?? 0);
      if (!FINISHED.includes(order.get('status')) && age < STALE_AFTER_MS) {
        tx.update(ref, { customerDeleted: true });
        return;
      }
      tx.update(ref, anonymousDetails);
      if (payment.exists) tx.update(paymentRef, anonymousPayment);
    });
  }

  async function releasePayment(paymentId) {
    const ref = payments.doc(paymentId);
    const hasOrder = await db.runTransaction(async (tx) => {
      const [payment, order] = await tx.getAll(ref, orders.doc(paymentId));
      if (order.exists) return true;
      const open = ['pending', 'review'].includes(payment.get('status'));
      tx.update(ref, open ? { 'order.customerDeleted': true } : anonymousPayment);
      return false;
    });
    if (hasOrder) await releaseOrder(paymentId);
  }

  /** Runs on every order change: finishes what `remove` had to postpone. */
  async function onOrderUpdated(orderId, order) {
    if (
      order?.customerDeleted === true &&
      order.userId !== DELETED &&
      FINISHED.includes(order.status)
    ) {
      await releaseOrder(orderId);
    }
  }

  return { remove, onOrderUpdated };
}

async function inBatches(items, run) {
  for (let index = 0; index < items.length; index += 20) {
    await Promise.all(items.slice(index, index + 20).map(run));
  }
}

module.exports = { createAccounts, anonymousPayment };
