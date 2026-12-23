class CloudRetryPolicy {
  static DateTime nextCheckTime({
    required String status,
    required int attempts,
  }) {
    final now = DateTime.now().toUtc();

    switch (status) {
      case 'not_found':
        // Fail võib pilve jõuda hiljem.
        return now.add(const Duration(hours: 1));

      case 'failed':
        // Võrgu- või API-vea korral proovime uuesti.
        if (attempts <= 1) {
          return now.add(const Duration(minutes: 15));
        }

        if (attempts == 2) {
          return now.add(const Duration(minutes: 30));
        }

        if (attempts == 3) {
          return now.add(const Duration(hours: 1));
        }

        return now.add(const Duration(hours: 3));

      case 'deleted':
        // Lõpetatud pilveteenust enam ei kontrollita.
        return now;

      case 'expired':
        // Aegunud kirje jääb alles, automaatset kontrolli ei planeerita.
        return now;

      default:
        // Esmane kontroll.
        return now;
    }
  }
}
