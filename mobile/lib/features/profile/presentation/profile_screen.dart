import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/app/widgets/language_menu.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/locale/locale_controller.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_sign_out.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/theme/theme_mode_controller.dart';
import 'package:fishtactix/features/auth/presentation/google_button.dart';
import 'package:fishtactix/features/fishing_pressure/presentation/pressure_consent_tile.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_settings.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_sync_conflicts.dart';
import 'package:fishtactix/features/profile/data/profile_repository.dart';
import 'package:fishtactix/features/profile/presentation/profile_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final StreamProvider<ProfileView?> _profileProvider =
    StreamProvider.autoDispose<ProfileView?>((ref) {
      final session = ref.watch(sessionControllerProvider);
      if (session is! SignedIn) {
        return Stream.value(null);
      }
      return ref.watch(profileRepositoryProvider).watch(session.account.id);
    });

final StreamProvider<Preference?> _guestPreferencesProvider =
    StreamProvider.autoDispose<Preference?>(
      (ref) =>
          ref.watch(profileRepositoryProvider).watchPreferences(guestUserId),
    );

/// Profile fields sync in the background; device settings stay local.
/// Both work without a connection. A guest sees the
/// local settings and an invitation to sign in.
class ProfileScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    if (ref.watch(sessionControllerProvider) is Guest) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.profileTitle)),
        body: const _GuestProfile(),
      );
    }

    final profile = ref.watch(_profileProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: profile.when(
        data: (view) => view == null
            ? Center(child: Text(l10n.loading))
            : _ProfileForm(view: view),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(l10n.errorUnknown)),
      ),
    );
  }
}

class _ProfileForm extends ConsumerWidget {
  const new({required this.view});

  final ProfileView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final repo = ref.read(profileRepositoryProvider);
    final userId = view.profile.userId;
    final methods = view.fishingMethods.toSet();

    Future<void> update(Map<String, Object?> changes) =>
        repo.updateProfile(userId, changes);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        const FishingSyncConflictNotice(),
        ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: Text(l10n.publicIdLabel),
          subtitle: Text(
            '#${view.profile.publicId}',
            style: theme.textTheme.titleLarge,
          ),
          trailing: const Icon(Icons.copy),
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: '#${view.profile.publicId}'),
            );
            showMessage(l10n.copied);
          },
        ),
        const SizedBox(height: 8),
        _NicknameField(
          initial: view.profile.nickname ?? '',
          onSaved: (value) => update({'nickname': value}),
        ),
        _Section(l10n.experienceLabel),
        _ChoiceChips(
          options: ProfileLabels.experience(l10n),
          selected: view.profile.experience,
          onSelected: (value) => update({'experience': value}),
        ),
        _Section(l10n.fishingFromLabel),
        _ChoiceChips(
          options: ProfileLabels.fishingFrom(l10n),
          selected: view.profile.fishingFrom,
          onSelected: (value) => update({'fishing_from': value}),
        ),
        _Section(l10n.fishingMethodsLabel),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, :value) in ProfileLabels.methods(
              l10n,
            ).entries)
              FilterChip(
                label: Text(value),
                selected: methods.contains(key),
                onSelected: (on) => update({
                  'fishing_methods': [
                    for (final code in ProfileLabels.methods(l10n).keys)
                      if (code == key ? on : methods.contains(code)) code,
                  ],
                }),
              ),
          ],
        ),
        if (view.preferences case final Preference prefs)
          _UnitsSection(prefs: prefs),
        const PressureConsentTile(),
        const FishingAutoSettingsTile(),
        const _LanguageSection(),
        const _ThemeSection(),
        const SizedBox(height: 32),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: Text(l10n.signOut),
          onPressed: ref.watch(signOutPromptProvider)
              ? null
              : () => requestSignOut(context, ref),
        ),
      ],
    );
  }
}

class _GuestProfile extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(_guestPreferencesProvider).value;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.guestProfileTitle,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(l10n.guestProfileBody, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 16),
                const GoogleButton(),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => context.push(AppRoutes.login),
                  child: Text(l10n.signInWithEmail),
                ),
                TextButton(
                  onPressed: () => context.push(AppRoutes.register),
                  child: Text(l10n.registerWithEmail),
                ),
              ],
            ),
          ),
        ),
        if (prefs != null) _UnitsSection(prefs: prefs),
        const FishingAutoSettingsTile(),
        const _LanguageSection(),
        const _ThemeSection(),
      ],
    );
  }
}

class _UnitsSection extends ConsumerWidget {
  const new({required this.prefs});

  final Preference prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(profileRepositoryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(l10n.unitsTitle),
        for (final MapEntry(key: kind, value: (title, options))
            in ProfileLabels.units(l10n).entries)
          _UnitRow(
            title: title,
            options: options,
            value: _unitValue(prefs, kind),
            stacked: kind == 'speed' || kind == 'pressure',
            onChanged: (value) => repo.updateUnit(prefs.userId, kind, value),
          ),
      ],
    );
  }

  static String _unitValue(Preference p, String kind) => switch (kind) {
    'length' => p.lengthUnit,
    'distance' => p.distanceUnit,
    'weight' => p.weightUnit,
    'temperature' => p.temperatureUnit,
    'speed' => p.speedUnit,
    _ => p.pressureUnit,
  };
}

class _LanguageSection extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeControllerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(l10n.languageLabel),
        DropdownButtonFormField<String>(
          initialValue: locale?.languageCode ?? '',
          items: [
            DropdownMenuItem(value: '', child: Text(l10n.languageSystem)),
            for (final code in supportedLanguageCodes)
              DropdownMenuItem(value: code, child: Text(languageNames[code]!)),
          ],
          onChanged: (code) => ref
              .read(localeControllerProvider.notifier)
              .select(code == null || code.isEmpty ? null : Locale(code)),
        ),
      ],
    );
  }
}

class _ThemeSection extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(themeModeControllerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(l10n.themeLabel),
        SegmentedButton<ThemeMode>(
          segments: [
            ButtonSegment(
              value: ThemeMode.system,
              icon: const Icon(Icons.brightness_auto_outlined),
              label: Text(l10n.themeSystem),
            ),
            ButtonSegment(
              value: ThemeMode.light,
              icon: const Icon(Icons.light_mode_outlined),
              label: Text(l10n.themeLight),
            ),
            ButtonSegment(
              value: ThemeMode.dark,
              icon: const Icon(Icons.dark_mode_outlined),
              label: Text(l10n.themeDark),
            ),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (selected) => ref
              .read(themeModeControllerProvider.notifier)
              .select(selected.single),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _ChoiceChips extends StatelessWidget {
  const new({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final Map<String, String> options;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final MapEntry(:key, :value) in options.entries)
        ChoiceChip(
          label: Text(value),
          selected: selected == key,
          // Tapping the selected chip clears the choice (fields are optional).
          onSelected: (on) => onSelected(on ? key : null),
        ),
    ],
  );
}

class _UnitRow extends StatelessWidget {
  const new({
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.stacked = false,
  });

  final String title;
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final control = SegmentedButton<String>(
      expandedInsets: stacked ? EdgeInsets.zero : null,
      showSelectedIcon: false,
      segments: [
        for (final MapEntry(:key, :value) in options.entries)
          ButtonSegment(value: key, label: Text(value)),
      ],
      selected: {value},
      onSelectionChanged: (selection) => onChanged(selection.single),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Text(title), const SizedBox(height: 8), control],
            )
          : Row(
              children: [
                Expanded(child: Text(title)),
                control,
              ],
            ),
    );
  }
}

class _NicknameField extends StatefulWidget {
  const new({required this.initial, required this.onSaved});

  final String initial;
  final ValueChanged<String?> onSaved;

  @override
  State<_NicknameField> createState() => _NicknameFieldState();
}

class _NicknameFieldState extends State<_NicknameField> {
  static final _pattern = RegExp(
    r'^[\p{L}\p{N}][\p{L}\p{N} ._-]{1,31}$',
    unicode: true,
  );

  late final _controller = TextEditingController(text: widget.initial);
  final _formKey = GlobalKey<FormFieldState<String>>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (value == widget.initial || !_formKey.currentState!.validate()) {
      return;
    }
    widget.onSaved(value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Focus(
      onFocusChange: (focused) {
        if (!focused) {
          _save();
        }
      },
      child: TextFormField(
        key: _formKey,
        controller: _controller,
        maxLength: 32,
        textInputAction: TextInputAction.done,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: InputDecoration(
          labelText: l10n.nicknameLabel,
          helperText: l10n.nicknameHint,
        ),
        validator: (v) {
          final value = (v ?? '').trim();
          return value.isEmpty || _pattern.hasMatch(value)
              ? null
              : l10n.nicknameInvalid;
        },
        onFieldSubmitted: (_) => _save(),
      ),
    );
  }
}
