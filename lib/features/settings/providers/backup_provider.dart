import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../../data/backup/backup_service.dart';
import '../../../data/datasources/dictionary_db.dart';

final backupServiceProvider = FutureProvider<BackupService>((ref) async {
  return BackupService(await DictionaryDatabase.instance.database, await getApplicationDocumentsDirectory());
});
