import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:url_launcher/url_launcher.dart';
// import 'package:provider/provider.dart';

// import '../models/analyte.dart';
import '../models/crm_item.dart';
import '../models/crm_detail.dart';
import '../screens/properties_page.dart';
// import '../screens/spectrum_page.dart';
import '../services/crm_service.dart';
import '../services/pubchem_service.dart';
import '../widgets/analyte_table.dart';
// import '../global_state.dart';
import '../models/pubchem_data.dart'; // Import PubChemData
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
  _CrmSearchPageState createState() => _CrmSearchPageState();
}

/// The private State class for [CrmSearchPage].
///
/// Manages the state and logic for CRM searching, analyte searching,
/// and detail loading. It handles user input for searching CRMs and 
/// analytes, displays CRM details, and allows users to view analyte
/// properties. It interacts with [CrmService] to fetch CRM data, 
/// [PubChemService] to retrieve PubChem data for analytes, and 
/// updates the [GlobalState] with selected analytes.
class _CrmSearchPageState extends State<CrmSearchPage> {
  /// Controller for the CRM search input field.
  final TextEditingController _searchController = TextEditingController();
  
  /// Controller for the new searchable CRM dropdown text field.
  final TextEditingController _crmDropdownController = TextEditingController();
  
  /// Focus node to detect when the searchable dropdown is active.
  late FocusNode _crmDropdownFocusNode;

  /// Service for interacting with the CRM data API.
  /// Used to fetch lists of CRMs and their detailed information.
  final CrmService _crmService = CrmService();

  /// Service for interacting with the PubChem data API.
  /// Used to fetch compound information and synonyms.
  final PubChemService _pubChemService = PubChemService();

  /// A list of [CrmItem] objects representing the CRMs fetched
  /// either initially or via a search query.
  List<CrmItem> _crmItems = [];
  
  /// A list of [CrmItem] objects to be displayed in the searchable dropdown.
  /// This list is filtered based on the text in _crmDropdownController.
  List<CrmItem> _filteredCrmItems = [];

  /// The ID of the currently selected CRM from the dropdown.
  /// This will be used as the unique value for the DropdownMenuItem.
  String? _selectedCrmId;

  /// The detailed information ([CrmDetail]) for the currently selected CRM.
  /// This object contains the summary, DOI, publication date, and analyte data.
  CrmDetail? _selectedDetail;

  /// A flag indicating whether data is currently being loaded from the services.
  bool _isLoading = false;

  /// A flag indicating whether a search has been initiated and is currently loading.
  bool _isSearching = false;

  /// A flag indicating whether the initial loading of CRMs has completed.
  /// Used to display a loading indicator only during the initial fetch.
  bool _initialLoadComplete = false;

  /// Stores any error message encountered during data loading or processing.
  /// This message is displayed to the user.
  String? _errorMessage;

  /// A flag indicating whether a severe error has occurred that should
  /// be displayed prominently (e.g., in red text).
  bool _hasError = false;

  /// A flag to track if the dropdown text field has focus.
  bool _isDropdownFocused = false;

  // The local _selectedAnalytes state variable is no longer needed,
  // as selection is now managed by GlobalState.
  // List<Analyte> _selectedAnalytes = [];

  // _allAnalytes is no longer needed as AllAnalytesTable now only
  // displays analyte names and CRMs.
  // List<Analyte> _allAnalytes = [];

  /// Analyte name -> CRMs (from the last search) that contain that analyte.
  Map<String, List<CrmItem>> _analyteCrms = {};

  /// Terms an analyte name must CONTAIN to be listed (query + canonical name).
  Set<String> _matchTerms = {};

  /// Terms an analyte name must EQUAL to be listed (PubChem synonyms).
  /// Exact-only so short synonyms like 'DA' don't match unrelated names.
  Set<String> _exactTerms = {};

  /// The analyte row currently highlighted (drives the FAB).
  String? _selectedAnalyteName;

  /// Analyte rows currently expanded.
  final Set<String> _expandedAnalytes = {};

  /// A flag to indicate if a search has been performed.
  bool _hasSearched = false;

  // New state variables for "Did you mean?" functionality
  String? _canonicalNameSuggestion;
  // Store the last query so "Did you mean?" can swap only that query's term.
  String _lastSearchQuery = '';
  bool _showDidYouMean = false;

  /// InChIKeys of compounds already searched (for disabling them in the
  /// similar-compounds dropdown on the properties page).
  final Set<String> _searchedInchiKeys = {};

  /// Analyte name -> InChIKeys listed for it in the CRMs' analyte XML.
  final Map<String, Set<String>> _analyteInchiKeys = {};

  /// InChIKeys of the compounds searched so far (resolved via PubChem).
  /// An analyte is listed if any of its InChIKeys is in this set.
  final Set<String> _matchKeys = {};

  /// First block of an InChIKey (the 14-character connectivity layer).
  String _block(String key) => key.split('-').first;

  @override
  void initState() {
    super.initState();
    // Initialize the FocusNode and add a listener.
    _crmDropdownFocusNode = FocusNode();
    _crmDropdownFocusNode.addListener(() {
      setState(() {
        _isDropdownFocused = _crmDropdownFocusNode.hasFocus;
      });
    });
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

  /// Fetches the initial list of [CrmItem]s from the [CrmService].
  ///
  /// This method is called once when the widget initializes to populate
  /// the CRM dropdown with available CRMs. It manages the loading state,
  /// error handling, and updates [_crmItems] and [_selectedCrmId].
  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
      _crmItems = []; // Explicitly clear items at the start
      _filteredCrmItems = []; // Clear filtered items as well
      _selectedCrmId = null; // Clear previous selection
      _selectedDetail = null; // Clear previous detail
      // _allAnalytes = []; // Clear all analytes on initial load
      _analyteCrms = {};
      _selectedAnalyteName = null;
      _expandedAnalytes.clear();
      _hasSearched = false; // Reset search flag
    });

    try {
      final fetchedItems = await _crmService.loadInitialData();
      final uniqueItems = fetchedItems.toSet().toList();
      uniqueItems.sort((a, b) => a.name.compareTo(b.name));

      if (mounted) {
        setState(() {
          _crmItems = uniqueItems;
          _filteredCrmItems = List.from(_crmItems); // Initialize filtered list
          _initialLoadComplete = true;
          _isLoading = false; // Set loading to false here
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _handleError(e.toString());
          _isLoading = false; // Also set loading to false on error
        });
      }
    }
  }

  /// Searches for CRMs based on the provided [query].
  ///
  /// The query is resolved through PubChem to a canonical name and InChIKey.
  /// The NRC repository is searched with the query, the canonical name and
  /// the InChIKey. Each resulting CRM's analyte XML is then fetched to get 
  /// analyte names and InChIKeys, and analytes are listed only if their 
  /// InChIKey equals the query's. Analytes with no InChIKey, or queries 
  /// PubChem can't resolve, fall back to name matching.
  ///
  /// [query]: The search term entered by the user.
  Future<void> _searchCrm(String query) async {
    // Only carry over earlier results if a search has already run since the
    // last reset. After a reset (or on first load), _crmItems holds the full
    // initial list from _loadInitialData().
    final List<CrmItem> previousSearchItems =
        _hasSearched ? List<CrmItem>.from(_crmItems) : <CrmItem>[];

    setState(() {
      _isLoading = true;
      _isSearching = true; // Set to true when search starts
      _hasError = false;
      _errorMessage = null;
      _selectedCrmId = null; // Clear previous selection
      _selectedDetail = null; // Clear previous detail
      // Results now ACCUMULATE across searches, so these are no longer cleared
      // here. Use the reset button (_resetSearchPage) to start over.
      // _crmItems = []; // Explicitly clear items at the start
      // _filteredCrmItems = []; // Clear filtered items as well
      // _allAnalytes = []; // Clear all analytes when starting a new search
      // _analyteCrms = {};
      // _selectedAnalyteName = null;
      // _expandedAnalytes.clear();
      _hasSearched = true; // Set to true after a search is initiated
      _canonicalNameSuggestion = null; // Clear previous suggestion
      _showDidYouMean = false; // Reset "Did you mean?" flag
      _lastSearchQuery = query; // Store the current query
    });

    try {
      Set<String> searchTerms = {query}; // Start with the original query
      PubChemData? pubChemResult;
      String? actualCanonicalName; // Variable to hold the canonical name found
      String queryKey = ''; // InChIKey of the query compound, if resolved

      try {
        // Attempt to get PubChem data for the query
        pubChemResult = await _pubChemService.getCompoundData(query);
        actualCanonicalName = pubChemResult.name; // Get the canonical name
        queryKey = pubChemResult.inchiKey.trim().toUpperCase();
        if (pubChemResult.inchiKey.isNotEmpty) {
          _searchedInchiKeys.add(pubChemResult.inchiKey); // Add inchikey
        }
        searchTerms.add(actualCanonicalName); // Add canonical name
        if (queryKey.isNotEmpty) searchTerms.add(queryKey);
      } catch (e) {
        // If PubChem lookup fails (e.g., query not found in PubChem),
        // we'll just proceed with the original query for the NRC search.
        debugPrint('PubChem lookup failed for "$query": $e');
      }

      // Check if a canonical name was found and it's different from the original query
      if (actualCanonicalName != null &&
          actualCanonicalName.toLowerCase() != query.toLowerCase()) {
        _canonicalNameSuggestion = actualCanonicalName;
        _showDidYouMean = true;
      }

      // Terms used to decide which analyte names are listed in the table.
      final matchTerms = <String>{query, if (actualCanonicalName != null) actualCanonicalName};
      final exactTerms = <String>{
        ...?pubChemResult?.synonyms,
      };

      Set<CrmItem> combinedResults = {};
      bool foundAnyNrcResults = false;

      // Perform NRC search for each relevant term (original query, canonical name, synonyms)
      for (String term in searchTerms) {
        if (term.isEmpty) continue; // Skip empty terms
        try {
          final nrcResults = await _crmService.searchCrm(term);
          combinedResults.addAll(nrcResults);
          if (nrcResults.isNotEmpty) {
            foundAnyNrcResults = true;
          }
        } catch (e) {
          debugPrint('NRC search failed for term "$term": $e');
          // Continue to the next term even if one NRC search fails.
        }
      }

      // // Fetch details for all items to populate _allAnalytes from search results
      // List<Analyte> tempAllAnalytes = [];
      // for (var item in combinedResults) {
      //   try {
      //     final detail = await _crmService.loadCrmDetail(item);
      //     for (var analyte in detail.analyteData ?? []) {
      //       // Null-aware operator to prevent errors
      //       tempAllAnalytes.add(
      //         Analyte(
      //           name: analyte.name,
      //           quantity: analyte.quantity,
      //           value: analyte.value,
      //           uncertainty: analyte.uncertainty,
      //           unit: analyte.unit,
      //           type: analyte.type,
      //           crmName: detail.title, // Add CRM name to analyte
      //           materialType: detail.materialType, // Pass materialType to Analyte
      //         ),
      //       );
      //     }
      //   } catch (detailError) {
      //     debugPrint(
      //       'Failed to load detail for CRM ${item.name}: $detailError',
      //     );
      //   }
      // }

      // CRMs from previous searches already have their analytes in
      // _analyteCrms, so only CRMs new to this search need a detail fetch.
      final alreadyLoaded = <String>{
        for (final crms in _analyteCrms.values)
          for (final c in crms) c.id,
      };

      // Seed with the existing results instead of starting empty.
      final Map<String, Map<String, CrmItem>> crmsByName = {
        for (final e in _analyteCrms.entries)
          e.key: {for (final c in e.value) c.id: c},
      };

      // Fetch analyte XML for all NEW items to extend the analyte -> CRMs map
      // and collect each analyte's InChIKeys.
      final Map<String, Set<String>> newKeys = {};
      for (var item in combinedResults) {
        if (alreadyLoaded.contains(item.id)) continue; // already in the map
        try {
          final axAnalytes = await _crmService.loadAnalyteXml(item);
          for (final a in axAnalytes) {
            final name = a.name.trim();
            if (name.isEmpty) continue;
            // Keyed by CRM id so each CRM appears once per analyte.
            crmsByName.putIfAbsent(name, () => {})[item.id] = item;
            if (a.inchiKeys.isNotEmpty) {
              newKeys.putIfAbsent(name, () => {}).addAll(a.inchiKeys);
            }
          }
        } catch (axError) {
          // Some CRMs may have no analyte XML: fall back to scraping the page
          // (names only, no InChIKeys).
          debugPrint(
            'Analyte XML failed for CRM ${item.name}: $axError; falling back',
          );
          try {
            final detail = await _crmService.loadCrmDetail(item);
            for (var analyte in detail.analyteData ?? []) {
              final name = analyte.name.trim();
              if (name.isEmpty) continue;
              crmsByName.putIfAbsent(name, () => {})[item.id] = item;
            }
          } catch (detailError) {
            debugPrint(
              'Failed to load detail for CRM ${item.name}: $detailError',
            );
          }
        }
      }

      // Update state after all asynchronous operations are complete
      if (mounted) {
        setState(() {
          // _crmItems = combinedResults.toList();
          // // Ensure _crmItems contains only unique CrmItem objects based on their ID
          // _crmItems = _crmItems
          //     .toSet()
          //     .toList(); // Requires CrmItem to override == and hashCode
          // Merge with previous results, de-duplicated by CRM id.
          final mergedCrms = {
            // for (final c in _crmItems) c.id: c,
            for (final c in previousSearchItems) c.id: c,
            for (final c in combinedResults) c.id: c,
          };
          _crmItems = mergedCrms.values.toList();
          _crmItems.sort(
            (a, b) => a.name.compareTo(b.name),
          ); // Sort by name for display
          // _allAnalytes = tempAllAnalytes;
          _analyteCrms = {
            for (final e in crmsByName.entries)
              e.key: (e.value.values.toList()
                ..sort((a, b) => a.name.compareTo(b.name))),
          };
          // Union the terms so earlier analytes stay visible in the table.
          _matchTerms = {..._matchTerms, ...matchTerms};
          _exactTerms = {..._exactTerms, ...exactTerms};
          // Remember which compounds were searched and which InChIKeys each
          // analyte carries, so the table can filter on InChIKey equality.
          if (queryKey.isNotEmpty) _matchKeys.add(queryKey);
          newKeys.forEach(
            (name, keys) =>
                _analyteInchiKeys.putIfAbsent(name, () => {}).addAll(keys),
          );
          _filteredCrmItems = List.from(_crmItems); // Update filtered list
          _crmDropdownController.clear(); // Clear dropdown text after search
          _searchController.clear(); // Ready for the next analyte

          // Check THIS search's results, not the accumulated list, so a failed
          // second search still shows a warning.
          // if (_crmItems.isEmpty) {
          if (combinedResults.isEmpty) {
            if (pubChemResult != null) {
              _handleError(
                'No CRMs found matching "$query" or its synonyms.',
                isWarning: true,
              );
            } else {
              _handleError('No results found for "$query".', isWarning: true);
            }
          } else if (!foundAnyNrcResults && pubChemResult != null) {
            // This case means PubChem found something, but NRC didn't return any CRMs for any of the terms.
            _handleError(
              'No CRMs found matching "$query" or its synonyms.',
              isWarning: true,
            );
          }
          _isLoading = false; // Set loading to false here
          _isSearching = false; // Set to false when search ends
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _handleError(e.toString());
          _isLoading = false; // Also set loading to false on error
          _isSearching = false; // Also set to false on error
        });
      }
    }
  }

  /// Fetches the detailed information ([CrmDetail]) for a selected CRM.
  ///
  /// This method is called when a user selects a CRM from the dropdown.
  /// It retrieves the full CRM details using [CrmService.loadCrmDetail]
  /// and updates the [_selectedDetail] state variable.
  ///
  /// [crmId]: The ID of the CRM for which to load details.
  Future<void> _loadCrmDetail(String crmId) async {
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
      _selectedDetail = null; // Clear previous detail
      _selectedCrmId = crmId; // Show the loader right away
    });

    try {
      // Find the CrmItem corresponding to the selected ID.
      final crmItem = _crmItems.firstWhere(
        (item) => item.id == crmId,
        orElse: () => throw Exception('CRM not found with ID: $crmId'),
      );

      final crmDetail = await _crmService.loadCrmDetail(crmItem);

      if (mounted) {
        setState(() {
          _selectedCrmId = crmId;
          _selectedDetail = crmDetail;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _handleError('Error fetching CRM details: ${e.toString()}');
          _selectedCrmId = null; // Return to the list instead of a blank page
          _isLoading = false;
        });
      }
    }
  }

  /// Handles and displays error or warning messages.
  ///
  /// This method updates the [_errorMessage] and [_hasError] state variables
  /// to reflect the status of data operations.
  ///
  /// [message]: The error or warning message to display.
  /// [isWarning]: A boolean flag indicating if the message is a warning (true)
  ///   or a critical error (false). Warnings are typically displayed in orange,
  ///   errors in red.
  void _handleError(String message, {bool isWarning = false}) {
    if (mounted) {
      setState(() {
        _errorMessage = message;
        _hasError = !isWarning;
      });
    }
  }

  /// Opens the properties page for the highlighted analyte.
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
  if (addedName != null && mounted) {
    _searchCrm(addedName); // accumulates into the existing results
  }
}

  // /// Navigates to the [PropertiesPage] for the first selected analyte.
  // ///
  // /// This method is called when the "View Selected Properties" button is pressed.
  // /// It pushes a new route to display the properties of the first analyte
  // /// in the [_selectedAnalytes] list.
  // void _navigateToPropertiesPage() {
  //   final selectedAnalytes = context.read<GlobalState>().selectedAnalytes;
  //   if (selectedAnalytes.isNotEmpty) {
  //     Navigator.push(
  //       context,
  //       MaterialPageRoute(
  //         builder: (context) =>
  //             PropertiesPage(selectedAnalyte: selectedAnalytes[0].name),
  //       ),
  //     );
  //   }
  // }

  // /// Navigates to the [SpectrumPage] for the first selected analyte.
  // ///
  // /// This method is called when the "View Selected Spectrum" button is pressed.
  // /// It pushes a new route to display the spectrum of the first analyte
  // /// in the [_selectedAnalytes] list.
  // void _navigateToSpectrumPage() {
  //   final selectedAnalytes = context.read<GlobalState>().selectedAnalytes;
  //   if (selectedAnalytes.isNotEmpty) {
  //     Navigator.push(
  //       context,
  //       MaterialPageRoute(
  //         builder: (context) =>
  //             SpectrumPage(selectedAnalyte: selectedAnalytes[0].name),
  //       ),
  //     );
  //   }
  // }

  /// Analyte names to list: unique, and only those matching the search.
  /// An analyte matches if any of its InChIKeys shares a connectivity block
  /// with a searched compound, or if its name matches the search terms.
  List<String> get _visibleAnalyteNames {
    final contains = _matchTerms
        .map((t) => t.trim().toLowerCase())
        .where((t) => t.isNotEmpty)
        .toList();
    final exact = _exactTerms.map((t) => t.trim().toLowerCase()).toSet();
    final matchBlocks = _matchKeys.map(_block).toSet();

    bool matches(String name) {
      final keys = _analyteInchiKeys[name];
      if (keys != null && keys.any((k) => matchBlocks.contains(_block(k)))) {
        return true;
      }
      final lower = name.toLowerCase();
      return exact.contains(lower) || contains.any(lower.contains);
    }

    return _analyteCrms.keys.where(matches).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  // /// Processes newly selected analytes by fetching their PubChem data
  // /// and adding them to the [GlobalState].
  // ///
  // /// This method is triggered by the [AnalyteTable]'s `onSelectionChanged`
  // /// callback when new analytes are selected. It uses [PubChemService]
  // /// to get chemical data for these analytes and then adds them, along
  // /// with their PubChem data, to the application's global state.
  // ///
  // /// [newlySelected]: A list of [Analyte] objects that have just been selected.
  // /// [context]: The current build context, used to access the [GlobalState] via `Provider.of`.
  // Future<void> _handleNewlySelectedAnalytes(
  //   List<Analyte> newlySelected,
  //   BuildContext context,
  // ) async {
  //   // Fetch PubChemData for each newly selected analyte
  //   final data = await PubChemService().getPubChemData(newlySelected);
  //   // Add the analytes and their PubChem data to the global state
  //   context.read<GlobalState>().addAnalytes(newlySelected, data);
  // }

  /// Resets the CRM search page to its initial state,
  /// clearing selected CRM details and showing the all analytes table.
  void _resetToAllAnalytes() {
    setState(() {
      _selectedCrmId = null; // Clear the selected CRM ID
      _selectedDetail = null; // Clear the detailed view
      _errorMessage = null; // Clear any error messages
      _hasError = false; // Clear error flag
      _crmDropdownController.clear(); // Clear the text in the new dropdown field
      _crmDropdownFocusNode.unfocus(); // Unfocus the text field
      // Do not clear _allAnalytes here. It should retain the data from the last search.
      // _allAnalytes = []; // This line is removed.
      _canonicalNameSuggestion = null; // Clear any 'Did you mean' suggestions
      _showDidYouMean = false; // Hide 'Did you mean' text
      // Manually repopulate the filtered list to ensure it's not empty
      // when the user clicks back into the text field.
      _filteredCrmItems = List.from(_crmItems);
    });
  }

  /// for reset button, resets to default search page state
  void _resetSearchPage() {
    setState(() {
      _selectedCrmId = null;
      _selectedDetail = null;
      _errorMessage = null;
      _hasError = false;
      _crmDropdownController.clear();
      _crmDropdownFocusNode.unfocus();
      _searchController.clear();
      _hasSearched = false;
      // _allAnalytes = [];
      _analyteCrms = {};
      _matchTerms = {};
      _exactTerms = {};
      _selectedAnalyteName = null;
      _expandedAnalytes.clear();
      _canonicalNameSuggestion = null;
      _showDidYouMean = false;
      _searchedInchiKeys.clear();
      _analyteInchiKeys.clear();
      _matchKeys.clear();
    });
    // Now, call the method to reload the initial CRM data
    _loadInitialData();
  }

  /// Handles the action when the "Did you mean?" suggestion is tapped.
  /// It updates the search controller with the canonical name and triggers
  /// a re-filtering of the analytes table.
  void _onDidYouMeanTapped() {
    if (_canonicalNameSuggestion != null) {
      setState(() {
        _showDidYouMean = false; // Hide the suggestion after it's used
        // Previously this replaced ALL terms, which would wipe earlier searches:
        // _matchTerms = {_canonicalNameSuggestion!}; // Re-filter the table
        // Now only the latest query's term is swapped for the canonical name.
        _matchTerms = {..._matchTerms}
          ..remove(_lastSearchQuery)
          ..add(_canonicalNameSuggestion!);
        _selectedAnalyteName = null; // The selected row may no longer be listed
        // _lastSearchQuery =
        //     _canonicalNameSuggestion!; // Update last search query to apply the new filter
      });
      // The AllAnalytesTable will be rebuilt with this new initialSearchText
      // when _selectedCrmId is null (meaning we're showing all analytes).
    }
  }
  
  /// Filters the [_crmItems] list based on the search query.
  void _filterCrmItems(String query) {
    if (query.isEmpty) {
      // If the query is empty, show all items
      setState(() {
        _filteredCrmItems = List.from(_crmItems);
      });
    } else {
      // Otherwise, filter items whose name contains the query (case-insensitive)
      setState(() {
        _filteredCrmItems = _crmItems
            .where((item) =>
                item.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
      });
    }
  }

  /// Builds the new searchable dropdown widget.
  Widget _buildSearchableDropdown() {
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
          onChanged: _filterCrmItems,
        ),
        // The list of filtered items is only shown when the text field has focus
        // and the list is not empty.
        if (_isDropdownFocused && _filteredCrmItems.isNotEmpty)
          TextFieldTapRegion(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(4.0),
              ),
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _filteredCrmItems.length,
                itemBuilder: (context, index) {
                  final item = _filteredCrmItems[index];
                  return ListTile(
                    title: Text(item.name),
                    onTap: () {
                      // When an item is tapped, update the selected CRM,
                      // load its details, and clear the filter.
                      setState(() {
                        _selectedCrmId = item.id;
                        _crmDropdownController.text = item.name;
                        _filteredCrmItems = []; // Hide the list after selection
                      });
                      _loadCrmDetail(item.id);
                      _crmDropdownFocusNode.unfocus(); // Unfocus the text field to hide the list
                    },
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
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
      floatingActionButton: (_hasSearched &&
              !_isSearching &&
              _selectedCrmId == null &&
              _selectedAnalyteName != null)
          ? FloatingActionButton.extended(
              onPressed: _navigateToPropertiesPage,
              icon: const Icon(Icons.science_outlined),
              label: const Text('View Properties'),
            )
          : null,
      body: _isLoading && !_initialLoadComplete && !_isSearching
          // Display the AnimatedLoader while initial data is loading.
          ? const Center(child: AnimatedLoader())
          : SingleChildScrollView(
            // Extra bottom padding so the FAB never covers the last row.
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  // Text field for searching CRMs by name.
                  TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Search Analytes (e.g. name, formula)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Button to submit the search query.
                  ElevatedButton(
                    onPressed: () {
                      if (_searchController.text.isNotEmpty) {
                        _searchCrm(_searchController.text);
                      }
                    },
                    child: const Text('Submit'),
                  ),
                  const SizedBox(height: 16),
                  // The dropdown for selecting a CRM is now placed here,
                  // just below the submit button. It will only render if
                  // a CRM has not been selected yet.
                  if (_selectedCrmId == null && _crmItems.isNotEmpty)
                    _buildSearchableDropdown(),
                  
                  const SizedBox(height: 16),

                  // Display error or warning messages if any.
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
                  // Display "Did you mean?" suggestion
                  if (_showDidYouMean && _canonicalNameSuggestion != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: Row(
                        children: [
                          const Text(
                            'Did you mean: ',
                            style: TextStyle(fontSize: 16),
                          ),
                          GestureDetector(
                            onTap: _onDidYouMeanTapped,
                            child: Text(
                              _canonicalNameSuggestion!,
                              style: const TextStyle(
                                fontSize: 16,
                                color: Colors.blue,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          const Text(
                            '?',
                            style: TextStyle(fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                  // Conditional rendering for the dropdown or loading indicator
                  if (_isSearching) // Show AnimatedLoader specifically for search
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 20.0),
                        child: AnimatedLoader(), // Replaced CircularProgressIndicator
                      ),
                    )
                  // Display all analytes table when search results are available and no CRM is selected
                  else if (_hasSearched && _selectedCrmId == null) // Show AllAnalytesTable only if a search has been performed and no specific CRM is selected
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // if (_allAnalytes.isNotEmpty) ...[
                        if (_visibleAnalyteNames.isNotEmpty) ...[
                          // Only show table if there are analytes
                          const SizedBox(height: 16),
                          // Use the new AllAnalytesTable widget
                          AllAnalytesTable(
                            // analytes: _allAnalytes,
                            // initialSearchText: _showDidYouMean &&
                            //         _canonicalNameSuggestion != null
                            //     ? _canonicalNameSuggestion!
                            //     : _lastSearchQuery,
                            // selectedAnalytes: globalState.selectedAnalytes,
                            // onSelectionChanged: (newSelection) {
                            //   final previousSelection = globalState.selectedAnalytes;

                            //   // Calculate newly added items by checking for object identity
                            //   final addedAnalytes = newSelection
                            //     .where((analyte) => !previousSelection.contains(analyte))
                            //     .toList();
                              
                            //   // Calculate removed items by checking for object identity
                            //   final removedAnalytes = previousSelection
                            //     .where((analyte) => !newSelection.contains(analyte))
                            //     .toList();

                            //   if (addedAnalytes.isNotEmpty) {
                            //     _handleNewlySelectedAnalytes(addedAnalytes, context);
                            //   }

                            //   if (removedAnalytes.isNotEmpty) {
                            //     globalState.removeAnalytes(removedAnalytes);
                            //   }
                            // },
                            analyteNames: _visibleAnalyteNames,
                            crmsByAnalyte: _analyteCrms,
                            selectedAnalyte: _selectedAnalyteName,
                            expandedAnalytes: _expandedAnalytes,
                            onAnalyteTapped: (name) => setState(() {
                              _selectedAnalyteName = 
                                _selectedAnalyteName == name ? null : name;
                            }),
                            onToggleExpanded: (name) => setState(() {
                              if (!_expandedAnalytes.add(name)) {
                                _expandedAnalytes.remove(name);
                              }
                            }),
                            onCrmTapped: (crm) => _loadCrmDetail(crm.id),
                          ),
                          const SizedBox(height: 24),
                        ],
                        if (_crmItems.isEmpty && _initialLoadComplete && !_isSearching)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20.0),
                            child: Center(
                              child: Text(
                                'No CRMs found. Try a different search.',
                                style: TextStyle(fontStyle: FontStyle.italic),
                              ),
                            ),
                          ),
                      ],
                    )
                  else if (_selectedCrmId != null && _selectedDetail == null)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 20.0),
                        child: AnimatedLoader(),
                      ),
                    )
                  // Display selected CRM details if available.
                  // Added a null check for _selectedDetail to prevent the crash
                  else if (_selectedCrmId != null && _selectedDetail != null) ...[
                    // "Back to All Analytes" button
                    ElevatedButton(
                      onPressed: _resetToAllAnalytes,
                      child: const Text('Back to All Analytes'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _selectedDetail!.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    // Render HTML summary using FlutterHtml widget.
                    Html(data: _selectedDetail!.summary),
                    const SizedBox(height: 8),
                    // Display material type of the CRM.
                    Text(
                      'Material Type: ${_selectedDetail!.materialType}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    // Display DOI with a clickable link if available.
                    if (_selectedDetail!.doi != null) ...[
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text('DOI: '),
                          InkWell(
                            onTap: () async {
                              String url = _selectedDetail!.doi!;
                              await launchUrl(
                                Uri.parse(url),
                                mode: LaunchMode.externalApplication,
                              );
                            },
                            child: Text(
                              _selectedDetail!.doi!,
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
                    // Display publication date if available.
                    if (_selectedDetail!.date != null)
                      Text('Publication date: ${_selectedDetail!.date}'),
                    // Table to display analytes within the selected CRM
                    // and allow users to select them.
                    AnalyteTable(
                      analytes: _selectedDetail!.analyteData,
                      // Selection no longer drives anything on this page.
                      // onSelectionChanged: (selected) {
                      //   final previousSelection = globalState.selectedAnalytes;

                      //   // Calculate newly added items by checking for object identity
                      //   final newlySelected = selected
                      //       .where((analyte) => !previousSelection.contains(analyte))
                      //       .toList();

                      //   // Calculate removed items by checking for object identity
                      //   final removedAnalytes = previousSelection
                      //       .where((analyte) => !selected.contains(analyte))
                      //       .toList();

                      //   if (newlySelected.isNotEmpty) {
                      //     _handleNewlySelectedAnalytes(newlySelected, context);
                      //   }

                      //   if (removedAnalytes.isNotEmpty) {
                      //     globalState.removeAnalytes(removedAnalytes);
                      //   }
                      // },
                    ),

                    // Properties and Spectrum buttons are no longer needed on this page
                    // const SizedBox(height: 16),
                    // // Button to navigate to the properties page for selected analytes.
                    // ElevatedButton(
                    //   onPressed: globalState.selectedAnalytes.isNotEmpty
                    //       ? _navigateToPropertiesPage
                    //       : null, // Button is disabled if no analytes are selected.
                    //   child: const Text('View Selected Properties'),
                    // ),

                    // const SizedBox(height: 8),
                    // // Button to navigate to the spectrum page for selected analytes.
                    // ElevatedButton(
                    //   onPressed: globalState.selectedAnalytes.isNotEmpty
                    //       ? _navigateToSpectrumPage
                    //       : null, // Button is disabled if no analytes are selected.
                    //   child: const Text('View Selected Spectrum'),
                    // ),
                  ],
                ],
              ),
            ),
    );
  }
}