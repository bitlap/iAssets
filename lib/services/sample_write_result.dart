/// Outcome of the local sampling transaction, independently of cloud upload.
enum SampleWriteResult {
  written,
  deduplicated,
  skippedIncomplete,
  failed;

  bool get accepted => this == written || this == deduplicated;
}

bool canSampleCloudSources({
  required bool syncEnabled,
  required bool available,
  required bool pending,
  required bool sourceError,
}) => !syncEnabled || (available && !pending && !sourceError);
