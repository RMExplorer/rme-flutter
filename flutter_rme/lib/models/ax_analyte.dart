/// An analyte as listed in a CRM's analyte XML (ax) record.
class AxAnalyte {
  /// The name of the analyte.
  final String name;

  /// The inchiKeys of the analyte. May be empty, may hold several.
  final Set<String> inchiKeys;

  /// Creates an [AxAnalyte] instance.
  const AxAnalyte({required this.name, required this.inchiKeys});
}