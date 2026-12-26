// Checkout payments through MarzPay.
//
// The app never talks to MarzPay and never decides what was paid:
//   1. `startPayment` prices the cart from Firestore, saves payments/{id} and
//      asks MarzPay to collect the money.
//   2. MarzPay calls `marzpayWebhook`. The webhook body is only a hint — we
//      always ask MarzPay's API for the real status before acting on it.
//   3. Once MarzPay confirms, orders/{id} is created in the same transaction
//      that marks the payment completed, so a payment yields exactly one order
//      and staff never see an order that hasn't been paid for.
// `checkPayment` (called by the app) and `reconcilePayments` (every 5 minutes)
// cover webhooks that arrive late or not at all.

const { FieldValue, Timestamp } = require('firebase-admin/firestore');
const { HttpsError } = require('firebase-functions/v2/https');
const logger = require('firebase-functions/logger');
const { anonymousPayment } = require('./account');
const {
  MIN_AMOUNT,
  MAX_AMOUNT,
  UUID_PATTERN,
  normalizeUgandanPhone,
  parseCollection,
  parseWebhook,
} = require('./marzpay');

const MAX_LINES = 100;
const MAX_QUANTITY = 1000;
const ATTEMPT_WINDOW_MS = 10 * 60 * 1000;
const MAX_ATTEMPTS = 5;
const EXPIRE_AFTER_MS = 24 * 60 * 60 * 1000;

function createPayments({ db, client, callbackUrl, onReview }) {
  const payments = db.collection('payments');

  async function start(uid, input) {
    const paymentId = input?.paymentId;
    if (!UUID_PATTERN.test(paymentId)) {
      throw new HttpsError('invalid-argument', 'Invalid payment reference.');
    }
    const phone = normalizeUgandanPhone(input.phone);
    if (!phone) {
      throw new HttpsError(
        'invalid-argument',
        'Enter a valid MTN or Airtel number, e.g. 0772123456.',
      );
    }

    const order = await buildOrder(uid, input);
    if (order.totalAmount < MIN_AMOUNT || order.totalAmount > MAX_AMOUNT) {
      throw new HttpsError(
        'failed-precondition',
        'Online payments must be between UGX 500 and UGX 10,000,000.',
      );
    }
    requireSameTotal(input, order);

    const ref = payments.doc(paymentId);
    const isNew = await reserve(ref, uid, {
      userId: uid,
      phone,
      amount: order.totalAmount,
      currency: 'UGX',
      status: 'pending',
      order,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    // A retry of the same request must not prompt the customer twice.
    if (!isNew) return summary(await ref.get());

    let collection;
    try {
      collection = parseCollection(
        await client().collect({
          amount: order.totalAmount,
          country: 'UG',
          method: 'mobile_money',
          phone_number: phone,
          reference: paymentId,
          description: `Ezer Fresh order ${paymentId.slice(0, 8).toUpperCase()}`,
          callback_url: callbackUrl,
        }),
      );
    } catch (error) {
      logger.error('MarzPay collection failed', {
        paymentId,
        status: error.status,
        errorMessage: error.message,
      });
      if (error.isRejection) {
        await settle(paymentId, { status: 'failed' });
        throw new HttpsError(
          'aborted',
          'The payment could not be started. You have not been charged.',
        );
      }
      // Timeout or 5xx: the prompt may still have reached the customer, so the
      // payment stays pending and the webhook decides. `problem` lets the app
      // say what is going on instead of waiting silently.
      await ref.update({ problem: 'no-response' });
      return summary(await ref.get());
    }

    // Everything needed to see why a customer got no prompt, minus their number.
    logger.info('MarzPay accepted collection', { paymentId, ...collection });
    await ref.update({
      marzpayUuid: collection.uuid,
      ...(collection.sandbox ? { problem: 'sandbox' } : {}),
      sandbox: collection.sandbox,
      updatedAt: FieldValue.serverTimestamp(),
    });
    // The create response only means "accepted". Even if it says completed,
    // confirm through the status endpoint like every other path.
    if (collection.status !== 'pending') await refresh(paymentId);
    return summary(await ref.get());
  }

  /** Places an order that the customer pays for in cash when it arrives. */
  async function placeCashOrder(uid, input) {
    const orderId = input?.orderId;
    if (!UUID_PATTERN.test(orderId)) {
      throw new HttpsError('invalid-argument', 'Invalid order reference.');
    }
    const ref = db.collection('orders').doc(orderId);
    // A repeat after a lost connection must succeed even if prices moved.
    const existing = await ref.get();
    if (!existing.exists || existing.get('userId') !== uid) {
      const order = await buildOrder(uid, input);
      if (!String(order.customerPhone).trim()) {
        throw new HttpsError(
          'failed-precondition',
          'Add your phone number so the rider can call you.',
        );
      }
      if (order.totalAmount > MAX_AMOUNT) {
        throw new HttpsError(
          'failed-precondition',
          'This order is too large. Please contact the shop.',
        );
      }
      requireSameTotal(input, order);
      await reserve(ref, uid, {
        ...order,
        status: 'Pending',
        createdAt: FieldValue.serverTimestamp(),
        paymentMethod: 'cash_on_delivery',
      });
    }
    return { orderId };
  }

  function requireSameTotal(input, order) {
    // Prices may have moved since the cart was filled. Never charge an amount
    // the customer has not seen.
    if (Number(input.expectedTotal) !== order.totalAmount) {
      throw new HttpsError(
        'failed-precondition',
        `Prices have changed. Your new total is UGX ${order.totalAmount.toLocaleString('en-US')}. Please review and try again.`,
        { reason: 'price-changed', totalAmount: order.totalAmount },
      );
    }
  }

  /** Prices the cart from the products collection, never from the client. */
  async function buildOrder(uid, input) {
    const lines = input.items;
    const valid =
      Array.isArray(lines) &&
      lines.length > 0 &&
      lines.length <= MAX_LINES &&
      lines.every(
        (line) =>
          typeof line?.productId === 'string' &&
          line.productId !== '' &&
          !line.productId.includes('/') &&
          Number.isInteger(line.quantity) &&
          line.quantity > 0 &&
          line.quantity <= MAX_QUANTITY,
      );
    if (!valid) throw new HttpsError('invalid-argument', 'Your cart is not valid.');

    const delivery = input.delivery ?? {};
    if (
      typeof delivery.address !== 'string' ||
      !delivery.address.trim() ||
      !Number.isFinite(delivery.latitude) ||
      !Number.isFinite(delivery.longitude)
    ) {
      throw new HttpsError('invalid-argument', 'Choose a delivery location.');
    }

    const [profile, ...products] = await db.getAll(
      db.collection('users').doc(uid),
      ...lines.map((line) => db.collection('products').doc(line.productId)),
    );
    const items = products.map((product, index) => {
      const price = product.get('price');
      if (!product.exists || !Number.isFinite(price) || price <= 0) {
        throw new HttpsError(
          'failed-precondition',
          'An item in your cart is no longer available. Please remove it and try again.',
        );
      }
      return {
        productId: product.id,
        name: product.get('name') ?? '',
        quantity: lines[index].quantity,
        price,
      };
    });

    return {
      userId: uid,
      items,
      totalAmount: Math.round(
        items.reduce((total, item) => total + item.price * item.quantity, 0),
      ),
      address: delivery.address.trim().slice(0, 500),
      apartmentSuite: String(delivery.apartmentSuite ?? '').slice(0, 200),
      latitude: delivery.latitude,
      longitude: delivery.longitude,
      customerName: profile.get('name') ?? '',
      customerPhone: profile.get('contact') ?? '',
      customerEmail: profile.get('email') ?? '',
    };
  }

  /**
   * Saves a new payment or cash order, limiting how often one account can do
   * so (each one buzzes someone's phone). Returns false for a repeat.
   */
  async function reserve(ref, uid, data) {
    const limitRef = db.collection('paymentLimits').doc(uid);
    return db.runTransaction(async (tx) => {
      const [existing, limit] = await tx.getAll(ref, limitRef);
      if (existing.exists) {
        if (existing.get('userId') !== uid) {
          throw new HttpsError('permission-denied', 'This belongs to another account.');
        }
        return false;
      }
      const now = Date.now();
      const recent = (limit.get('attempts') ?? []).filter(
        (time) => now - time < ATTEMPT_WINDOW_MS,
      );
      if (recent.length >= MAX_ATTEMPTS) {
        throw new HttpsError(
          'resource-exhausted',
          'Too many attempts. Please wait a few minutes and try again.',
        );
      }
      tx.set(limitRef, { attempts: [...recent, now] });
      tx.create(ref, data);
      return true;
    });
  }

  /**
   * Asks MarzPay for the current status and applies it. `hintUuid` comes from
   * a webhook and is only used when the original response never reached us; the
   * reference check below stops it from pointing at someone else's payment.
   */
  async function refresh(paymentId, hintUuid) {
    const snapshot = await payments.doc(paymentId).get();
    if (!snapshot.exists || snapshot.get('status') === 'completed') return;

    const uuid = snapshot.get('marzpayUuid') ?? hintUuid;
    if (!uuid) return;

    const collection = parseCollection(await client().getCollection(uuid));
    if (collection.reference !== paymentId) {
      logger.error('MarzPay reference mismatch', { paymentId, uuid });
      return;
    }
    if (collection.status === 'pending') {
      logger.info('MarzPay still pending', {
        paymentId,
        rawStatus: collection.rawStatus,
        provider: collection.provider,
        sandbox: collection.sandbox,
      });
      return;
    }
    if (
      collection.status === 'completed' &&
      collection.amount !== null &&
      collection.amount < snapshot.get('amount')
    ) {
      logger.error('MarzPay amount mismatch; needs manual review', {
        paymentId,
        expected: snapshot.get('amount'),
        received: collection.amount,
      });
      if (snapshot.get('status') !== 'review') {
        await settle(paymentId, { status: 'review', marzpayUuid: uuid });
        await onReview(paymentId);
      }
      return;
    }
    await settle(paymentId, {
      status: collection.status,
      marzpayUuid: uuid,
      sandbox: collection.sandbox || snapshot.get('sandbox') === true,
    });
  }

  /** Applies a final status, creating the order when the payment completed. */
  async function settle(paymentId, { status, marzpayUuid, sandbox = false }) {
    const ref = payments.doc(paymentId);
    await db.runTransaction(async (tx) => {
      const payment = await tx.get(ref);
      // Completed is final. A late success may still replace failed/expired:
      // if the money arrived, the customer gets the order.
      if (payment.get('status') === 'completed') return;

      const now = FieldValue.serverTimestamp();
      tx.update(ref, {
        status,
        updatedAt: now,
        ...(marzpayUuid ? { marzpayUuid, sandbox } : {}),
        ...(status === 'completed' ? { completedAt: now, orderId: paymentId } : {}),
        ...(status === 'failed' ? forgetDeletedCustomer(payment) : {}),
      });
      if (status === 'completed') {
        tx.create(db.collection('orders').doc(paymentId), {
          ...payment.get('order'),
          status: 'Pending',
          createdAt: now,
          paymentMethod: 'mobile_money',
          // Sandbox payments move no money, so they must never look paid.
          paymentStatus: sandbox ? 'test' : 'paid',
          paymentId,
          paidAt: now,
        });
      }
    });
  }

  async function check(uid, input) {
    if (!UUID_PATTERN.test(input?.paymentId)) {
      throw new HttpsError('invalid-argument', 'Invalid payment reference.');
    }
    const ref = payments.doc(input.paymentId);
    const snapshot = await ref.get();
    if (!snapshot.exists || snapshot.get('userId') !== uid) {
      throw new HttpsError('not-found', 'Payment not found.');
    }
    try {
      await refresh(input.paymentId);
    } catch (error) {
      logger.warn('Payment check failed', {
        paymentId: input.paymentId,
        message: error.message,
      });
    }
    return summary(await ref.get());
  }

  /** Returns the HTTP status to answer MarzPay with. */
  async function handleWebhook(body) {
    const event = parseWebhook(body);
    // Not a payment of ours (e.g. a payout event): acknowledge and ignore.
    if (!event) return 200;
    try {
      await refresh(event.reference, event.uuid);
      return 200;
    } catch (error) {
      logger.error('Webhook processing failed', {
        paymentId: event.reference,
        message: error.message,
      });
      return 500;
    }
  }

  async function reconcile(now = Date.now()) {
    const pending = await payments
      .where('status', '==', 'pending')
      .limit(200)
      .get();
    for (const payment of pending.docs) {
      try {
        await refresh(payment.id);
        const createdAt = payment.get('createdAt') ?? Timestamp.now();
        if (now - createdAt.toMillis() > EXPIRE_AFTER_MS) {
          await expire(payment.ref);
        }
      } catch (error) {
        logger.warn('Reconcile failed', {
          paymentId: payment.id,
          message: error.message,
        });
      }
    }
  }

  function expire(ref) {
    return db.runTransaction(async (tx) => {
      const payment = await tx.get(ref);
      if (payment.get('status') !== 'pending') return;
      tx.update(ref, {
        status: 'expired',
        updatedAt: FieldValue.serverTimestamp(),
        ...forgetDeletedCustomer(payment),
      });
    });
  }

  /** The customer deleted their account while this payment was open. */
  function forgetDeletedCustomer(payment) {
    return payment.get('order.customerDeleted') === true ? anonymousPayment : {};
  }

  function summary(snapshot) {
    return {
      paymentId: snapshot.id,
      status: snapshot.get('status'),
      amount: snapshot.get('amount'),
    };
  }

  return { start, check, placeCashOrder, handleWebhook, reconcile };
}

module.exports = { createPayments };
