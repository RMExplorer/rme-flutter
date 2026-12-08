import 'package:flutter/material.dart';
import 'package:flutter_rme/models/pubchem_data.dart';
import 'package:flutter_rme/services/pubchem_service.dart';
import 'package:flutter_rme/widgets/similar_compounds_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// A StatefulWidget that displays detailed properties of a selected chemical analyte.
/// 
/// Displays PubChem properties (IUPAC name, formula, weight, SMILES, InChIKey,
/// exact mass, TPSA, pKow, link to PubChem) for a chemical analyte, plus a
/// picker for similar compounds.
class PropertiesPage extends StatefulWidget {
  /// The name of the chemical analyte to display properties for.
  final String selectedAnalyte;

  /// InChIKeys listed for this analyte in the CRM analyte XML. Tried in order
  /// before falling back to a name search.
  final Set<String> inchiKeys;

  /// InChIKeys of compounds already in the search results (to disable them
  /// in the similar-compounds dropdown).
  final Set<String> existingInchiKeys;

  /// Creates a [PropertiesPage] with the given [selectedAnalyte]
  /// and a blank set of [existingInchiKeys].
  const PropertiesPage({
    super.key,
    required this.selectedAnalyte,
    this.inchiKeys = const {},
    this.existingInchiKeys = const {},
  });

  @override
  State<PropertiesPage> createState() => _PropertiesPageState();
}

/// The state for [PropertiesPage].
class _PropertiesPageState extends State<PropertiesPage> {
  // An instance of PubChemService to fetch compound data.
  final _pubChemService = PubChemService();
  
  // A Future that will hold the PubChemData for the selected compound.
  late final Future<PubChemData> _compoundData = _loadCompound();

  /// Tries each InChIKey first, then falls back to the analyte name.
  Future<PubChemData> _loadCompound() async {
    for (final key in widget.inchiKeys) {
      try {
        return await _pubChemService.getCompoundDataByInchiKey(key);
      } catch (e) {
        debugPrint('PubChem lookup by InChIKey failed for $key: $e');
      }
    }
    return _pubChemService.getCompoundData(widget.selectedAnalyte);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Compound Properties')),
      // FutureBuilder is used to asynchronously load compound data.
      body: FutureBuilder<PubChemData>(
        future: _compoundData,
        builder: (context, snapshot) {
          // Display a circular progress indicator while data is loading.
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return _buildError(snapshot.error!);
          return _buildContent(snapshot.data!);
        },
      ),
    );
  }

  Widget _buildError(Object error) {
    final message = error is CompoundNotFoundException
        ? 'Could not find PubChem data for ${widget.selectedAnalyte}'
        : 'Error: $error';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }

  Widget _buildContent(PubChemData data) {
    final cid = data.cid;

    // (title, value, optional tooltip)
    final properties = <(String, String, String?)>[
      ('IUPAC Name', data.iupacName, null),
      if (data.synonyms.isNotEmpty)
        (
          'Synonyms',
          data.synonyms.join(', '),
          'Top synonyms for this compound from PubChem',
        ),
      ('Molecular Formula', data.molecularFormula, null),
      if (data.molecularWeight != null)
        ('Molecular Weight', '${data.molecularWeight} g/mol', null),
      ('SMILES', data.smiles, null),
      ('InChIKey', data.inchiKey, null),
      if (data.exactMass != null)
        ('Exact Mass', '${data.exactMass} Da',
            'Based on the most abundant isotope of each individual element'),
      if (data.tpsa != null)
        ('Topological Polar Surface Area', '${data.tpsa} Å²', null),
      if (data.pKow != null) ('pKow', '${data.pKow}', null),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Showing Information on: ${data.name}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 20),
          if (data.imageUrl != null)
            Center(
              child: Image.network(
                data.imageUrl!,
                width: MediaQuery.of(context).size.width * 0.9,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          const SizedBox(height: 20),
          for (final (title, value, tooltip) in properties)
            _buildPropertySection(title: title, value: value, tooltip: tooltip),
          // The picker needs a CID, so both are skipped when there isn't one.
          if (cid != null) ...[
            _buildPubChemLink('https://pubchem.ncbi.nlm.nih.gov/compound/$cid'),
            SimilarCompoundsPicker(
              cid: (cid as num).toInt(),
              inchiKey: data.inchiKey,
              existingInchiKeys: widget.existingInchiKeys,
              // Hand the chosen name back to the page that opened this one.
              onAdd: (compound) => Navigator.pop(context, compound.name),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPubChemLink(String url) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('PubChem', style: TextStyle(fontWeight: FontWeight.bold)),
          InkWell(
            onTap: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: Text(
              url,
              style: const TextStyle(
                color: Colors.blue,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A bold [title] over a selectable [value], with an optional info icon
  /// that shows [tooltip].
  Widget _buildPropertySection({
    required String title,
    required String value,
    String? tooltip,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              // Display a tooltip icon if a tooltip message is provided.
              if (tooltip != null) ...[
                const SizedBox(width: 5),
                Tooltip(
                  message: tooltip,
                  child: const Icon(Icons.info_outline, size: 16),
                ),
              ],
            ],
          ),
          // Use SelectableText to allow users to copy the property value.
          SelectableText(value),
        ],
      ),
    );
  }
}