'use strict';

// App notifications for the Uvilo web app (Firebase Cloud Messaging).
//
// The Flutter app registers this worker only after the person turns on
// notifications, and only in builds made with --dart-define=FCM_VAPID_KEY.
// It runs in its own scope, separate from uvilo_sw.js (offline copy), and
// only shows reminders that arrive while no Uvilo tab is in front.
// Keep the SDK version in step with firebase_core_web
// (supportedFirebaseJsSdkVersion in the pub cache).
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-messaging-compat.js');

// Public web app identifiers (the same values as lib/firebase_options.dart).
firebase.initializeApp({
  apiKey: 'AIzaSyAuvfh_OCX1Nv_cLO8yrEHJbUmpGOu1kAk',
  appId: '1:715512178126:web:5dab01024cf9dbca82779f',
  messagingSenderId: '715512178126',
  projectId: 'clinical-solution-5dc1d',
  authDomain: 'clinical-solution-5dc1d.firebaseapp.com',
  storageBucket: 'clinical-solution-5dc1d.firebasestorage.app',
});

// Notification messages are shown by the SDK itself; opening one goes to
// the link the server set (webpush.fcmOptions.link, always this site).
firebase.messaging();
