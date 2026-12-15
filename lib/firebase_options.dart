import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase settings for the SellOrganise Firebase project (sellorganise-6878f).
/// Android uses the Android app's settings; PC (Windows) uses the web app's settings.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return android;
    }
    return web;
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDSPXsy5RqXLt62SlCS6oWg16Q6nsl0ve8',
    appId: '1:876825467330:web:e142ba3dd759875169de5b',
    messagingSenderId: '876825467330',
    projectId: 'sellorganise-6878f',
    authDomain: 'sellorganise-6878f.firebaseapp.com',
    storageBucket: 'sellorganise-6878f.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDSPXsy5RqXLt62SlCS6oWg16Q6nsl0ve8',
    appId: '1:876825467330:android:cda02aa31a7d3c4969de5b',
    messagingSenderId: '876825467330',
    projectId: 'sellorganise-6878f',
    storageBucket: 'sellorganise-6878f.firebasestorage.app',
  );
}
