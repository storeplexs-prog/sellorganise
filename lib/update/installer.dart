// Picks the real installer on phone/PC and a no-op on the web.
export 'installer_stub.dart' if (dart.library.io) 'installer_io.dart';
