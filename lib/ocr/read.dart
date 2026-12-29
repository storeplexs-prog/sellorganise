/// The text in a photo, read on this device itself: free, and the photo is
/// not sent anywhere.
library;

export 'read_io.dart' if (dart.library.html) 'read_web.dart';
