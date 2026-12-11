import 'package:flutter/foundation.dart';

/// Counts writes that Firestore has queued locally but the server has not yet
/// acknowledged, across every collection. The sync indicator reads it so a
/// queued sale or expense shows as "pending" until it reaches the server.
class PendingWriteTracker extends ChangeNotifier {
  PendingWriteTracker();

  static final PendingWriteTracker instance = PendingWriteTracker();

  int _count = 0;
  int get count => _count;
  bool get hasPending => _count > 0;

  /// Tracks [operation] until it settles, whether it succeeds or fails.
  void track(Future<void> operation) {
    _count++;
    notifyListeners();
    operation.whenComplete(() {
      _count--;
      notifyListeners();
    }).ignore();
  }
}
