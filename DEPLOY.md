# Deploying Ezer Fresh

Firebase project: `ezerfresh-f87af` (Blaze plan required for Cloud Functions).
Flutter: 3.41.9.

## 1. MarzPay keys (once)

Get the API key and secret from the MarzPay dashboard. Each command asks for the
value; never commit the keys or put them in the app.

```bash
firebase functions:secrets:set MARZPAY_API_KEY
```

```bash
firebase functions:secrets:set MARZPAY_API_SECRET
```

After changing a key, deploy the functions again.

## 2. Backend

```bash
npm ci --prefix functions
```

```bash
firebase deploy --only functions,firestore
```

If Firebase offers to delete indexes that are not in `firestore.indexes.json`,
answer **no**. New indexes take a few minutes to build; until then the order
lists can show an error.

## 3. Web

```bash
flutter build web --release --wasm
```

```bash
firebase deploy --only hosting
```

## 4. Android

Needs `android/key.properties` and the upload keystore on your machine.

```bash
flutter build appbundle --release
```

Upload `build/app/outputs/bundle/release/app-release.aab` in the Play Console.
Raise the number after `+` in `pubspec.yaml` if it was already used.

## 5. Check a real payment

1. Order something of at least UGX 500 as a customer and approve the prompt.
2. The order should appear in the app and in the admin Orders tab as
   "Paid by Mobile Money".
3. If not, look at `firebase functions:log --only startPayment,marzpayWebhook`.

"TEST payment" means MarzPay is still in sandbox mode and no money moved.

MarzPay is told where to send results with every payment, so no webhook has to be
set up in its dashboard. If one is needed, use
`https://us-central1-ezerfresh-f87af.cloudfunctions.net/marzpayWebhook`.

## How payment works

`startPayment` prices the cart from Firestore and asks MarzPay to charge the
customer. The order is created only after MarzPay's API confirms the payment
(`marzpayWebhook`, `checkPayment`, and `reconcilePayments` every 5 minutes). See
`functions/payments.js`. Run the backend tests with `npm test` in `functions/`
(needs the Firebase CLI and Java).
