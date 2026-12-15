// Web push for the browser version (Firebase Cloud Messaging). The
// browser shows the notification itself while Duel isn't in front; a tap
// opens the link the referee sends with it (webpush.fcm_options.link:
// an invite's join link, else the site). Same Firebase JS version as the
// FlutterFire web plugins load; same web app as FirebaseConfig.web.
importScripts('https://www.gstatic.com/firebasejs/13.0.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.0.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyCdDMVqWRIxwwG5Snu_ScJ6RMyI6uTPJfk',
  appId: '1:790990305285:web:645fd256db3a2fe346846c',
  messagingSenderId: '790990305285',
  projectId: 'dingo-duel',
  authDomain: 'dingo-duel.firebaseapp.com',
  storageBucket: 'dingo-duel.firebasestorage.app',
});

firebase.messaging();
