import 'dart:convert';

import 'package:hamrash_admin/api/models/pay/bank.dart';
import 'package:hamrash_admin/services/image_cache_manager.dart';

/// The list of Nigerian banks, microfinance banks and wallets the payout
/// account picker offers, from the open ng-bank-logos project
/// (`dist/banks_NGN.json`).
///
/// The list is read once and kept in memory for the rest of the session. On
/// disk it goes through the app's file cache, so a later launch works
/// offline with the copy it last downloaded.
class BankService {
  BankService({Future<String> Function()? loadJson})
    : _loadJson = loadJson ?? _download;

  /// Where the list lives (jsDelivr serves the project's `main` branch).
  static const listUrl =
      'https://cdn.jsdelivr.net/gh/Nigerian-Bank-Logos/ng-bank-logos@main/dist/banks_NGN.json';

  final Future<String> Function() _loadJson;

  List<Bank>? _banks;
  Future<List<Bank>>? _loading;

  /// The list if it has been read already, otherwise null.
  List<Bank>? get cached => _banks;

  /// Every bank, A–Z by name. A second call while the first is still
  /// running shares its answer; a failed read is tried again next time.
  Future<List<Bank>> banks() {
    final ready = _banks;
    if (ready != null) return Future.value(ready);
    return _loading ??= _read().whenComplete(() => _loading = null);
  }

  Future<List<Bank>> _read() async {
    final decoded = jsonDecode(await _loadJson());
    final rows = decoded is Map ? decoded['banks'] : decoded;
    if (rows is! List) {
      throw const FormatException('The bank list is not in the shape expected');
    }
    final banks = Bank.sorted([
      for (final row in rows)
        if (row is Map) Bank.fromJson(Map<String, dynamic>.from(row)),
    ]);
    if (banks.isEmpty) throw const FormatException('The bank list is empty');
    return _banks = banks;
  }

  static Future<String> _download() async {
    final file = await AppImageCacheManager.instance.getSingleFile(listUrl);
    return file.readAsString();
  }
}
