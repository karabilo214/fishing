import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';

String fishingDate(DateTime time, AppLocalizations l) {
  final value = DateFormat.yMd(l.localeName).add_Hm().format(time.toUtc());
  return '$value UTC';
}

String fishingHistoryLabel(FishingSession session, AppLocalizations l) {
  final time = fishingDate(session.startedAt, l);
  final status = session.status == 'active'
      ? l.fishingActive
      : l.fishingCompleted;
  return '$time · $status';
}
