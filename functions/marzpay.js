// Thin MarzPay API client plus the pure helpers the payment flow relies on.
// No Firebase imports here, so everything can be unit-tested in isolation.

const DEFAULT_BASE_URL = 'https://wallet.wearemarz.com/api/v1';
const MIN_AMOUNT = 500;
const MAX_AMOUNT = 10000000;
const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

class MarzPayError extends Error {
  /**
   * @param {string} message
   * @param {number} status HTTP status, or 0 when no response was received.
   */
  constructor(message, status = 0) {
    super(message);
    this.name = 'MarzPayError';
    this.status = status;
  }

  /** True only when MarzPay definitely refused the request. */
  get isRejection() {
    return this.status >= 400 && this.status < 500 && this.status !== 408;
  }
}

function createMarzPayClient({ apiKey, apiSecret, baseUrl = DEFAULT_BASE_URL }) {
  const authorization = `Basic ${Buffer.from(`${apiKey}:${apiSecret}`).toString('base64')}`;

  async function request(method, path, body) {
    let response;
    let raw;
    try {
      response = await fetch(`${baseUrl}${path}`, {
        method,
        headers: {
          Authorization: authorization,
          Accept: 'application/json',
          'Content-Type': 'application/json',
        },
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(30000),
      });
      raw = await response.text();
    } catch (error) {
      throw new MarzPayError(`MarzPay is unreachable: ${error.message}`);
    }

    let parsed;
    try {
      parsed = JSON.parse(raw);
    } catch {
      throw new MarzPayError('MarzPay returned an unreadable response', response.status);
    }
    if (!response.ok) {
      throw new MarzPayError(
        parsed?.message || `MarzPay request failed (${response.status})`,
        response.status,
      );
    }
    if (parsed?.status === 'error') {
      throw new MarzPayError(parsed.message || 'MarzPay refused the request', 422);
    }
    return parsed;
  }

  return {
    collect: (params) => request('POST', '/collect-money', params),
    getCollection: (uuid) =>
      request('GET', `/collect-money/${encodeURIComponent(uuid)}`),
  };
}

/** Ugandan mobile number in any common format -> +256XXXXXXXXX, or null. */
function normalizeUgandanPhone(value) {
  const digits = String(value ?? '').replace(/[\s\-().]/g, '');
  const match = /^(?:\+?256|0)?(7\d{8})$/.exec(digits);
  return match ? `+256${match[1]}` : null;
}

/** Collapses MarzPay's status words to: completed | failed | pending. */
function normalizeStatus(status) {
  switch (String(status ?? '').toLowerCase()) {
    case 'completed':
    case 'successful':
      return 'completed';
    case 'failed':
    case 'cancelled':
      return 'failed';
    default:
      return 'pending';
  }
}

/** Reads the fields we use out of a collect-money create/status response. */
function parseCollection(response) {
  const data = response?.data ?? {};
  const transaction = data.transaction ?? {};
  const amount = data.collection?.amount?.raw ?? transaction.amount?.raw;
  const sandbox =
    response?.status === 'sandbox' ||
    data.metadata?.sandbox_mode === true ||
    data.collection?.mode === 'sandbox';
  return {
    uuid: UUID_PATTERN.test(transaction.uuid) ? transaction.uuid : null,
    reference: transaction.reference ?? null,
    status: normalizeStatus(transaction.status),
    rawStatus: transaction.status ?? null,
    provider: data.collection?.provider ?? null,
    amount: amount === undefined || amount === null ? null : Number(amount),
    sandbox,
  };
}

/** Pulls the transaction uuid/reference from either MarzPay webhook shape. */
function parseWebhook(body) {
  const event = body?.data?.transaction ? body.data : body;
  const uuid = event?.transaction?.uuid;
  const reference = event?.transaction?.reference;
  if (!UUID_PATTERN.test(uuid) || !UUID_PATTERN.test(reference)) return null;
  return { uuid, reference };
}

module.exports = {
  DEFAULT_BASE_URL,
  MIN_AMOUNT,
  MAX_AMOUNT,
  UUID_PATTERN,
  MarzPayError,
  createMarzPayClient,
  normalizeUgandanPhone,
  normalizeStatus,
  parseCollection,
  parseWebhook,
};
