import 'package:connectivity_plus/connectivity_plus.dart';

class ConnectivityGuard {
  ConnectivityGuard._();

  static final ConnectivityGuard instance = ConnectivityGuard._();

  final Connectivity _connectivity = Connectivity();

  Future<bool> get isOnline async {
    try {
      final results = await _connectivity.checkConnectivity().timeout(const Duration(seconds: 2));
      if (results.isEmpty) {
        return false;
      }
      return !results.contains(ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  Future<bool> get isCellular async {
    try {
      final results = await _connectivity.checkConnectivity().timeout(const Duration(seconds: 2));
      if (results.isEmpty) {
        return false;
      }
      final hasMobile = results.contains(ConnectivityResult.mobile);
      final hasUnmetered = results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet);
      return hasMobile && !hasUnmetered;
    } catch (_) {
      return false;
    }
  }
}
