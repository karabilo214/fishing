import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef SessionEpochState = ({int value, bool ending});

/// Invalidates private I/O across logout and same-account re-entry.
class SessionEpoch extends Notifier<SessionEpochState> {
  @override
  SessionEpochState build() => (value: 0, ending: false);
  int advance({bool endingSession = false}) {
    state = (value: state.value + 1, ending: endingSession);
    return state.value;
  }
}

final sessionEpochProvider = NotifierProvider<SessionEpoch, SessionEpochState>(
  SessionEpoch.new,
);
