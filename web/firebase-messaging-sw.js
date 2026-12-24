importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyA5pLUtdDV3B3NkmzZ-DbQJY-YIQOlc3xA',
  authDomain: 'ezerfresh-f87af.firebaseapp.com',
  projectId: 'ezerfresh-f87af',
  storageBucket: 'ezerfresh-f87af.firebasestorage.app',
  messagingSenderId: '562553165879',
  appId: '1:562553165879:web:40f7258a3985dafdcdc7b2',
  measurementId: 'G-T69TWKT6KQ',
});

// Every push we send carries a `notification` and a link (functions/index.js),
// so Firebase shows it and opens the app on click by itself. Showing it here
// as well would display each notification twice.
firebase.messaging();
