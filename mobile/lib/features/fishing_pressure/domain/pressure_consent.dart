class PressureConsent {
  const new({
    this.enabled = false,
    this.version,
    this.pending = false,
    this.conflict = false,
    this.failed = false,
  });
  final bool enabled;
  final int? version;
  final bool pending;
  final bool conflict;
  final bool failed;
}
