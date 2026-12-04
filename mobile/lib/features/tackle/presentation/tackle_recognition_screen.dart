// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
// Localized consent and summaries retain formatter line layout.

import 'dart:async';
import 'dart:io';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_category_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_editor.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_info_notice.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_labels.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class TackleRecognitionScreen extends ConsumerStatefulWidget {
  const new({
    this.returnSelection = false,
    this.attachedPhotoIds = const {},
    super.key,
  });
  final bool returnSelection;
  final Set<String> attachedPhotoIds;
  @override
  ConsumerState<TackleRecognitionScreen> createState() => _RecognitionState();
}

class _RecognitionState extends ConsumerState<TackleRecognitionScreen> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  String? mediaId;
  String? requestId;
  bool busy = false;
  bool attach = false;
  final selected = <String>{};
  Timer? timer;
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch &&
      ref.read(mediaOwnerContextProvider).cloudAllowed;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!current || busy || requestId == null) return;
      final items = ref
          .read(tackleRecognitionsProvider(access.ownerId!))
          .asData
          ?.value;
      final saved = items?.where((item) => item.id == requestId).firstOrNull;
      if (saved != null && saved.pending && saved.operationId != null) {
        unawaited(
          ref
              .read(tackleRecognitionRepositoryProvider)
              .poll(saved.owner, saved.id),
        );
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> action(Future<void> Function() body) async {
    if (busy || !current) return;
    setState(() => busy = true);
    try {
      await body();
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).recognitionUnavailable),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> consent({bool recover = false}) async {
    final l = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(recover ? l.recognitionRecover : l.recognitionConsent),
            content: SingleChildScrollView(
              child: Text(
                '${recover ? l.recognitionRecoverConsent : l.recognitionCost}\n\n${l.recognitionDisclosure}',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l.tackleCancel),
              ),
              FilledButton(
                key: const ValueKey('recognition-consent'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(l.confirmButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final owner = ref.watch(recognitionOwnerProvider);
    ref.watch(mediaOwnerContextProvider);
    if (owner == null || !current) {
      return Scaffold(
        appBar: AppBar(title: Text(l.recognitionTitle)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TackleInfoNotice(l.recognitionGate),
            FilledButton(
              onPressed: () => context.push<void>('/login'),
              child: Text(l.recognitionSignIn),
            ),
          ],
        ),
      );
    }
    final records =
        ref.watch(tackleRecognitionsProvider(owner)).asData?.value ?? [];
    final saved = records.where((value) => value.id == requestId).firstOrNull;
    final assets = ref.watch(mediaAssetsProvider(owner)).asData?.value;
    final asset = assets?.where((value) => value.id == mediaId).firstOrNull;
    final repo = ref.read(tackleRecognitionRepositoryProvider);
    String? hash;
    final variants = asset?.remote?['variants'];
    if (variants is List<Object?> && asset?.remoteDeleted == false) {
      for (final value in variants) {
        if (value is Map<String, Object?> && value['variant'] == 'processed') {
          hash = value['sha256'] as String?;
        }
      }
    }
    final ready = hash != null && asset?.remote?['id'] == mediaId;
    final answer = saved?.answer;
    final sourceCurrent =
        saved != null && saved.mediaId == mediaId && hash == saved.sourceSha256;
    final units =
        ref.watch(displayUnitsProvider).asData?.value ?? const DisplayUnits();
    final formatter = MeasurementFormatter(units: units, l10n: l);
    final alreadyAttached =
        mediaId != null && widget.attachedPhotoIds.contains(mediaId);
    return Scaffold(
      appBar: AppBar(title: Text(l.recognitionTitle)),
      body: ListView(
        key: const ValueKey('recognition-list'),
        padding: const EdgeInsets.all(16),
        children: [
          TackleInfoNotice('${l.recognitionOnePhoto}\n\n${l.recognitionCost}'),
          OutlinedButton(
            key: const ValueKey('recognition-choose-photo'),
            onPressed: busy
                ? null
                : () async {
                    final result = await Navigator.push<List<String>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TacklePhotoPicker(
                          selected: mediaId == null ? [] : [mediaId!],
                          singleSelection: true,
                        ),
                      ),
                    );
                    if (result != null && current) {
                      setState(() {
                        mediaId = result.singleOrNull;
                        requestId = null;
                        selected.clear();
                        attach = false;
                      });
                    }
                  },
            child: Text(l.recognitionChoose),
          ),
          const SizedBox(height: 12),
          if (asset?.thumbnail != null)
            FutureBuilder<File>(
              future: ref
                  .read(mediaRepositoryProvider)
                  .files
                  .resolve(asset!.thumbnail!.path),
              builder: (context, snapshot) => snapshot.data == null
                  ? const SizedBox.shrink()
                  : Image.file(
                      snapshot.data!,
                      height: 140,
                      errorBuilder: (_, _, _) => AvailableText(l.noData),
                    ),
            ),
          if (mediaId != null && !ready) ...[
            TackleInfoNotice(l.recognitionUploadFirst),
            if (asset != null && !asset.remoteDeleted)
              FilledButton(
                onPressed: busy
                    ? null
                    : () => action(
                        () => ref
                            .read(mediaRepositoryProvider)
                            .enqueueUpload(owner, mediaId!),
                      ),
                child: Text(l.mediaUpload),
              ),
          ],
          const SizedBox(height: 12),
          if (saved == null || !saved.pending)
            FilledButton(
              key: const ValueKey('recognition-start'),
              onPressed: busy || !ready
                  ? null
                  : () async {
                      if (!await consent() || !current) return;
                      await action(() async {
                        final id = await repo.start(
                          mediaId!,
                          l.localeName.split('_').first,
                        );
                        if (current && id != null) {
                          setState(() {
                            requestId = id;
                            selected.clear();
                            attach = false;
                          });
                        }
                      });
                    },
              child: Text(l.tackleRecognize),
            ),
          if (saved != null) ...[
            if (saved.pending)
              Text(
                saved.operationId == null
                    ? l.recognitionUncertain
                    : l.recognitionPending,
              ),
            if (saved.pending && saved.operationId == null)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (!await consent(recover: true) || !current) return;
                        await action(() => repo.submit(owner, saved.id));
                      },
                child: Text(l.recognitionRecover),
              ),
            if (saved.pending && saved.operationId != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () => action(() => repo.poll(owner, saved.id)),
                child: Text(l.recognitionCheck),
              ),
            if (saved.errorCode != null)
              Text(switch (saved.errorCode) {
                'quota_exhausted' => l.recQuotaExhausted,
                'recognition_source_unavailable' =>
                  l.recognitionSourceUnavailable,
                _ => l.recognitionUnavailable,
              }),
            if (answer != null) ...[
              const SizedBox(height: 16),
              Text(l.recognitionSaved),
              Text(
                DateFormat.yMd(l.localeName)
                    .add_Hm()
                    .format(answer.checkedAt.toLocal()),
              ),
              TackleInfoNotice(l.recognitionReviewNotice),
              for (final advice in answer.advice)
                ListTile(
                  title: Text(advice.title),
                  subtitle: Text(
                    [
                      advice.reason,
                      ...advice.warnings,
                      if (advice.confidence != null)
                        l.recConfidence(
                          NumberFormat(
                            '0.##',
                            l.localeName,
                          ).format(advice.confidence),
                        ),
                    ].join('\n'),
                  ),
                ),
              for (final warning in answer.warnings)
                Text(switch (warning) {
                  'ai_interpretation_not_guaranteed' =>
                    l.recognitionReviewNotice,
                  'recognition_requires_confirmation' =>
                    l.recognitionReviewNotice,
                  'recognition_measurements_unverified' =>
                    l.recognitionMeasurementWarning,
                  _ => l.recognitionWarning,
                }),
              if (answer.missing.isNotEmpty) Text(l.recMissingHeading),
              for (final missing in answer.missing)
                Text(
                  TackleRecognitionAnswer.fields.contains(missing)
                      ? tackleFieldLabel(l, missing)
                      : missing == 'photos'
                      ? l.tacklePhotos
                      : missing,
                ),
              if (!sourceCurrent)
                InformationNotice(text: l.recognitionSourceUnavailable),
              if (answer.proposed == null) Text(l.recognitionNoFields),
              if (answer.proposed case final Map<String, Object?> fields) ...[
                Text(l.recognitionReview),
                for (final key in TackleRecognitionAnswer.fields)
                  CheckboxListTile(
                    key: ValueKey('recognition-field-$key'),
                    value: selected.contains(key),
                    onChanged: !sourceCurrent || fields[key] == null
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              selected.add(key);
                            } else {
                              selected.remove(key);
                            }
                          }),
                    title: Text(tackleFieldLabel(l, key)),
                    subtitle: AvailableText(
                      fields[key] == null
                          ? l.noData
                          : switch (key) {
                              'category' => tackleCategoryLabel(
                                l,
                                TackleCategory.values.byName(
                                  fields[key]! as String,
                                ),
                                ref
                                    .watch(tackleCategoryCatalogProvider)
                                    .asData
                                    ?.value,
                              ),
                              'length_m' => formatter.length(
                                (fields[key]! as num).toDouble(),
                                fractionDigits: 3,
                              ),
                              'weight_kg' => formatter.weight(
                                (fields[key]! as num).toDouble(),
                                fractionDigits: 3,
                              ),
                              _ => fields[key].toString(),
                            },
                    ),
                  ),
                if (alreadyAttached)
                  Text(l.recognitionAlreadyAttached)
                else
                  CheckboxListTile(
                    title: Text(l.recognitionAttachPhoto),
                    value: attach,
                    onChanged: sourceCurrent
                        ? (value) => setState(() => attach = value ?? false)
                        : null,
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('recognition-apply'),
                  onPressed: !sourceCurrent || selected.isEmpty
                      ? null
                      : () {
                          final selection = TackleRecognitionSelection(
                            requestId: saved.id,
                            fields: Set.unmodifiable(selected),
                            attachPhoto: attach && !alreadyAttached,
                          );
                          if (widget.returnSelection) {
                            Navigator.pop(context, selection);
                          } else {
                            Navigator.pushReplacement<void, void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TackleEditor(
                                  ownerId: owner,
                                  recognitionSelection: selection,
                                ),
                              ),
                            );
                          }
                        },
                  child: Text(l.recognitionApply),
                ),
              ],
            ],
          ],
          const SizedBox(height: 16),
          if (records.isNotEmpty)
            ExpansionTile(
              title: Text(l.recognitionSaved),
              children: [
                for (final record in records)
                  ListTile(
                    title: Text(
                      record.answer != null
                          ? l.recognitionSaved
                          : record.phase == 'failed'
                          ? l.recognitionUnavailable
                          : record.operationId == null
                          ? l.recognitionUncertain
                          : l.recognitionPending,
                    ),
                    onTap: () => setState(() {
                      requestId = record.id;
                      mediaId = record.mediaId;
                      selected.clear();
                      attach = false;
                    }),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
