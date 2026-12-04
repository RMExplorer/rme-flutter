import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/crm_item.dart';
import '../models/crm_detail.dart';
import '../screens/properties_page.dart';
import '../services/crm_service.dart';
import '../services/pubchem_service.dart';
import '../widgets/analyte_table.dart';
import '../models/pubchem_data.dart';
import '../widgets/all_analytes_table.dart';
import '../ui_elements/animated_loader.dart';

/// A StatefulWidget that provides a user interface for searching and
/// interacting with Certified Reference Materials (CRMs).
///
/// This page allows users to search for analytes, expand them to see the CRMs 
/// that contain them, open a CRM's details, and navigate to an analyte's
/// properties page. It integrates with [CrmService] to fetch CRM data and 
/// [PubChemService] to enrich analyte data.
class CrmSearchPage extends StatefulWidget {
  /// Constructs a [CrmSearchPage].
  const CrmSearchPage({super.key});

  @override
  State<CrmSearchPage> createState() => _CrmSearchPageState();
}

/// The private State class for [CrmSearchPage].
///
/// Manages the state and logic for CRM searching, analyte searching,
/// and detail loading. 
class _CrmSearchPageState extends State<CrmSearchPage> {
  /// Controller for the CRM search input field.
  final TextEditingController _searchController = TextEditingController();
  
  /// Controller for the searchable CRM dropdown text field.
  final TextEditingController _crmDropdownController = TextEditingController();
  
  /// Focus node to detect when the searchable dropdown is active.
  final FocusNode _crmDropdownFocusNode = FocusNode();

  /// Service for interacting with the CRM data API.
  /// Used to fetch lists of CRMs and their detailed information.
  final CrmService _crmService = CrmService();

  /// Service for interacting with the PubChem data API.
  /// Used to fetch compound information and synonyms.
  final PubChemService _pubChemService = PubChemService();

  /// A list of [CrmItem] objects for the dropdown: the full list 
  /// until the first search, then the accumulated search results.
  List<CrmItem> _crmItems = [];

  /// The ID of the currently selected CRM from the dropdown.
  String? _selectedCrmId;

  /// The detailed information ([CrmDetail]) for the currently selected CRM.
  CrmDetail? _selectedDetail;

  /// A flag indicating whether data is currently being loaded from start up.
  bool _isInitialLoading = true;

  /// A flag indicating whether a search has been initiated and is currently loading.
  bool _isSearching = false;

  /// A flag to indicate if a search has been performed.
  bool _hasSearched = false;

  /// Stores any error message encountered during data loading or processing.
  /// This message is displayed to the user.
  String? _errorMessage;

  /// A flag indicating whether a severe error has occurred that should
  /// be displayed prominently (e.g., in red text).
  bool _hasError = false;

  /// Analyte name -> CRMs that contain it (every analyte seen so far).
  final Map<String, List<CrmItem>> _analyteCrms = {};

  /// Analyte name -> InChIKeys listed for it in the CRMs' analyte XML.
  final Map<String, Set<String>> _analyteInchiKeys = {};

  /// Analyte names that matched at least one search.
  final Set<String> _visibleAnalytes = {};

  /// InChIKeys of compounds already searched (for disabling them in the
  /// similar-compounds dropdown on the properties page).
  final Set<String> _searchedInchiKeys = {};

  // The analyte row currently highlighted (drives the FAB).
  String? _selectedAnalyteName;

  /// Analyte rows currently expanded.
  final Set<String> _expandedAnalytes = {};

  @override
  void initState() {
    super.initState();
    // Rebuild when focus changes so the dropdown list shows/hides.
    _crmDropdownFocusNode.addListener(() => setState(() {}));
    // Load the initial list of CRMs when the page is first initialized.
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _crmDropdownController.dispose();
    _crmDropdownFocusNode.dispose();
    super.dispose();
  }

  /// Dropdown items filtered by the text currently in the dropdown field.
  List<CrmItem> get _filteredCrmItems {
    final q = _crmDropdownController.text.trim().toLowerCase();
    if (q.isEmpty) return _crmItems;
    return _crmItems.where((c) => c.name.toLowerCase().contains(q)).toList();
  }

  /// Matched analyte names, alphabetical.
  List<String> get _visibleAnalyteNames => _visibleAnalytes.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  Set<String> get _loadedCrmIds => {
    for (final crms in _analyteCrms.values)
      for (final c in crms) c.id,
  };

  /// Fetches the initial list of [CrmItem]s from the [CrmService].
  ///
  /// This method is called once when the widget initializes to populate
  /// the CRM dropdown with available CRMs. It manages the loading state,
  /// error handling, and updates [_crmItems] and [_selectedCrmId].
  Future<void> _loadInitialData() async {
    setState(() {
      _hasError = false;
      _errorMessage = null;
      _crmItems = []; // Explicitly clear items at the start
    });

    try {
      final items = (await _crmService.loadInitialData()).toSet().toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      if (mounted) {
        setState(() {
          _crmItems = items;
          _isInitialLoading = false; // Set loading to false here
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _handleError(e.toString());
          _isInitialLoading = false; // Also set loading to false on error
        });
      }
    }
  }

  /// Fetches the details for [item].
  Future<void> _loadCrmDetail(CrmItem item) async {
    setState(() {
      _errorMessage = null;
      _hasError = false;
      _selectedDetail = null;
      _selectedCrmId = item.id; // shows the loader right away
    });

    try {
      final detail = await _crmService.loadCrmDetail(item);
      if (!mounted) return;
      setState(() => _selectedDetail = detail);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _handleError('Error fetching CRM details: $e');
        _selectedCrmId = null; // back to the list instead of a blank page
      });
    }
  }

  /// Searches for CRMs containing [query] and adds the results to the
  /// accumulated ones.
  ///
  /// 1. Resolve the query via PubChem (canonical name + InChIKey).
  /// 2. Search the NRC repository with the query, canonical name and InChIKey.
  /// 3. Load the analyte XML of each CRM not seen before.
  /// 4. Mark every known analyte that matches this query as visible.
  Future<void> _searchCrm(String query) async {
    final hadSearched = _hasSearched;
    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _errorMessage = null;
      _hasError = false;
      _selectedCrmId = null;
      _selectedDetail = null;
    });

    try {
      final compound = await _resolveCompound(query);
      final key = _normalizeKey(compound?.inchiKey);

      final crms = await _findCrms({
        query,
        if (compound != null) compound.name,
        if (key.isNotEmpty) key,
      });

      // Only CRMs new to this session need their analytes fetched.
      final loaded = _loadedCrmIds;
      final newCrms = {
        for (final c in crms)
          if (!loaded.contains(c.id)) c.id: c,
      }.values.toList();
      final newAnalytes = await Future.wait(newCrms.map(_loadAnalytes));

      if (!mounted) return;
      setState(() {
        for (var i = 0; i < newCrms.length; i++) {
          newAnalytes[i].forEach((name, keys) {
            _analyteCrms.putIfAbsent(name, () => []).add(newCrms[i]);
            _analyteInchiKeys.putIfAbsent(name, () => {}).addAll(keys);
          });
        }
        for (final list in _analyteCrms.values) {
          list.sort((a, b) => a.name.compareTo(b.name));
        }

        // Before the first search _crmItems is the full initial list; drop it.
        final previous = hadSearched ? _crmItems : const <CrmItem>[];
        _crmItems = ({
          for (final c in [...previous, ...crms]) c.id: c,
        }.values.toList())
          ..sort((a, b) => a.name.compareTo(b.name));

        if (key.isNotEmpty) _searchedInchiKeys.add(key);
        _markMatches(query, compound, key);

        _crmDropdownController.clear();
        _searchController.clear();

        if (crms.isEmpty) {
          _handleError('No CRMs found matching "$query".', isWarning: true);
        }
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _handleError(e.toString());
        _isSearching = false;
      });
    }
  }

  /// Looks the query up in PubChem. Returns null if it can't be resolved.
  Future<PubChemData?> _resolveCompound(String query) async {
    try {
      return await _pubChemService.getCompoundData(query);
    } catch (e) {
      debugPrint('PubChem lookup failed for "$query": $e');
      return null;
    }
  }

  /// Searches the NRC repository for each term and returns the combined CRMs.
  Future<Set<CrmItem>> _findCrms(Set<String> terms) async {
    final results = await Future.wait(
      terms.where((t) => t.isNotEmpty).map((term) async {
        try {
          return await _crmService.searchCrm(term);
        } catch (e) {
          debugPrint('NRC search failed for term "$term": $e');
          return <CrmItem>[];
        }
      }),
    );
    return {for (final list in results) ...list};
  }

  /// Returns analyte name -> InChIKeys for one CRM.
  ///
  /// Uses the analyte XML; if that fails, scrapes the CRM page instead
  /// (names only, so no InChIKeys).
  Future<Map<String, Set<String>>> _loadAnalytes(CrmItem item) async {
    try {
      final result = <String, Set<String>>{};
      for (final a in await _crmService.loadAnalyteXml(item)) {
        final name = a.name.trim();
        if (name.isEmpty) continue;
        result.putIfAbsent(name, () => {}).addAll(a.inchiKeys);
      }
      return result;
    } catch (axError) {
      debugPrint('Analyte XML failed for ${item.name}: $axError; falling back');
      try {
        final detail = await _crmService.loadCrmDetail(item);
        return {
          for (final a in detail.analyteData ?? [])
            if (a.name.trim().isNotEmpty) a.name.trim(): <String>{},
        };
      } catch (detailError) {
        debugPrint('Failed to load detail for ${item.name}: $detailError');
        return {};
      }
    }
  }

  /// Marks every known analyte that matches this search as visible.
  ///
  /// An analyte matches if one of its InChIKeys shares the searched
  /// compound's connectivity block, or if its name contains the query or the
  /// canonical name. All known analytes are checked, so earlier-loaded CRMs
  /// can match a later query. Matches are never removed until a reset.
  void _markMatches(String query, PubChemData? compound, String key) {
  final queryBlock = key.isEmpty ? '' : _block(key);
  final terms = {query, if (compound != null) compound.name}
      .map((t) => t.trim().toLowerCase())
      .where((t) => t.isNotEmpty)
      .toList();

  for (final name in _analyteCrms.keys) {
    final keys = _analyteInchiKeys[name];
    final keyMatch = queryBlock.isNotEmpty &&
        keys != null &&
        keys.any((k) => _block(k) == queryBlock);
    final lower = name.toLowerCase();
    if (keyMatch || terms.any(lower.contains)) {
      _visibleAnalytes.add(name);
      if (keys != null) {
        _searchedInchiKeys.addAll(
          keys.map(_normalizeKey).where((k) => k.isNotEmpty),
        );
      }
    }
  }
}

  String _normalizeKey(String? key) => (key ?? '').trim().toUpperCase();

  /// First block of an InChIKey (the 14-character connectivity layer).
  String _block(String key) => _normalizeKey(key).split('-').first;

  /// Handles and displays error or warning messages.
  ///
  /// [message]: The error or warning message to display.
  /// [isWarning]: A boolean flag indicating if the message is a warning (true)
  ///   or a critical error (false). Warnings are typically displayed in orange,
  ///   errors in red. Call inside setState.
  void _handleError(String message, {bool isWarning = false}) {
    _errorMessage = message;
    _hasError = !isWarning;
  }

  void _submitSearch() {
    final query = _searchController.text.trim();
    if (query.isNotEmpty) _searchCrm(query);
  }

  /// Opens the properties page for the highlighted analyte. If the user picks
  /// a similar compound there, it is searched and added to the results.
  Future<void> _navigateToPropertiesPage() async {
    final name = _selectedAnalyteName;
    if (name == null) return;
    final addedName = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (context) => PropertiesPage(
          selectedAnalyte: name,
          inchiKeys: _analyteInchiKeys[name] ?? const {},
          existingInchiKeys: _searchedInchiKeys,
        ),
      ),
    );
    if (addedName != null && mounted) _searchCrm(addedName);
  }

  /// Leaves the CRM detail view and returns to the analytes table.
  void _resetToAllAnalytes() {
    setState(() {
      _selectedCrmId = null;
      _selectedDetail = null;
      _errorMessage = null;
      _hasError = false;
      _crmDropdownController.clear();
      _crmDropdownFocusNode.unfocus();
    });
  }

  /// Clears all accumulated results and reloads the initial CRM list.
  void _resetSearchPage() {
    _searchController.clear();
    setState(() {
      _hasSearched = false;
      _analyteCrms.clear();
      _analyteInchiKeys.clear();
      _visibleAnalytes.clear();
      _searchedInchiKeys.clear();
      _selectedAnalyteName = null;
      _expandedAnalytes.clear();
    });
    _resetToAllAnalytes();
    _loadInitialData();
  }

  Widget get _loader => const Center(
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: 20.0),
      child: AnimatedLoader(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final showFab = _hasSearched &&
        !_isSearching &&
        _selectedCrmId == null &&
        _selectedAnalyteName != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NRC CRM Digital Repository'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reset Search',
            onPressed: _resetSearchPage,
          ),
        ],
      ),
      floatingActionButton: showFab
          ? FloatingActionButton.extended(
              onPressed: _navigateToPropertiesPage,
              icon: const Icon(Icons.science_outlined),
              label: const Text('View Properties'),
            )
          : null,
      body: _isInitialLoading && !_isSearching
          ? const Center(child: AnimatedLoader())
          : SingleChildScrollView(
              // Extra bottom padding so the FAB never covers the last row.
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Search Analytes (e.g. name, formula)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: _submitSearch,
                    child: const Text('Submit'),
                  ),
                  const SizedBox(height: 16),
                  if (_selectedCrmId == null && _crmItems.isNotEmpty)
                    _buildSearchableDropdown(),
                  const SizedBox(height: 16),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: _hasError ? Colors.red : Colors.orange,
                        ),
                      ),
                    ),
                  if (_isSearching)
                    _loader
                  else if (_selectedCrmId != null)
                    ..._buildCrmDetail()
                  else if (_hasSearched)
                    ..._buildResults(),
                ],
              ),
            ),
    );
  }

  /// Text field with a filtered list of CRMs underneath while it has focus.
  Widget _buildSearchableDropdown() {
    final items = _filteredCrmItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _crmDropdownController,
          focusNode: _crmDropdownFocusNode,
          decoration: const InputDecoration(
            labelText: 'Search and Select a CRM',
            border: OutlineInputBorder(),
            suffixIcon: Icon(Icons.search),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (_crmDropdownFocusNode.hasFocus && items.isNotEmpty)
          TextFieldTapRegion(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(4.0),
              ),
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ListTile(
                    title: Text(item.name),
                    onTap: () {
                      _crmDropdownController.text = item.name;
                      _crmDropdownFocusNode.unfocus();
                      _loadCrmDetail(item);
                    },
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  /// The analytes table (or an empty-state message) for the current results.
  List<Widget> _buildResults() {
    final names = _visibleAnalyteNames;
    return [
      if (names.isNotEmpty) ...[
        const SizedBox(height: 16),
        AllAnalytesTable(
          analyteNames: names,
          crmsByAnalyte: _analyteCrms,
          selectedAnalyte: _selectedAnalyteName,
          expandedAnalytes: _expandedAnalytes,
          onAnalyteTapped: (name) => setState(() {
            _selectedAnalyteName = _selectedAnalyteName == name ? null : name;
          }),
          onToggleExpanded: (name) => setState(() {
            if (!_expandedAnalytes.add(name)) _expandedAnalytes.remove(name);
          }),
          onCrmTapped: _loadCrmDetail,
        ),
        const SizedBox(height: 24),
      ],
      if (_crmItems.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20.0),
          child: Center(
            child: Text(
              'No CRMs found. Try a different search.',
              style: TextStyle(fontStyle: FontStyle.italic),
            ),
          ),
        ),
    ];
  }

  /// The selected CRM's details, or a loader while they are being fetched.
  List<Widget> _buildCrmDetail() {
    final detail = _selectedDetail;
    if (detail == null) return [_loader];

    final doi = detail.doi;
    return [
      ElevatedButton(
        onPressed: _resetToAllAnalytes,
        child: const Text('Back to All Analytes'),
      ),
      const SizedBox(height: 16),
      Text(detail.title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Html(data: detail.summary),
      const SizedBox(height: 8),
      Text(
        'Material Type: ${detail.materialType}',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 8),
      if (doi != null) ...[
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('DOI: '),
            InkWell(
              onTap: () => launchUrl(
                Uri.parse(doi),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(
                doi,
                style: const TextStyle(
                  color: Colors.blue,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      if (detail.date != null) Text('Publication date: ${detail.date}'),
      AnalyteTable(analytes: detail.analyteData),
    ];
  }
}