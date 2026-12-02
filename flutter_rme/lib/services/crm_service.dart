import 'package:html/dom.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart' as xml;
import 'package:html/parser.dart' as parser;
import '../models/crm_item.dart';
import '../models/crm_detail.dart';
import '../models/analyte.dart';
import '../models/ax_analyte.dart';

/// A service class for interacting with the NRC Digital Repository to fetch CRM (Certified Reference Material) data.
class CrmService {
  /// CRM id -> parsed analyte XML, so repeat searches don't refetch.
  final Map<String, List<AxAnalyte>> _axCache = {};

  /// Loads analyte names and InChIKeys from the CRM's analyte XML record.
  Future<List<AxAnalyte>> loadAnalyteXml(CrmItem crmItem) async {
    final id = crmItem.id.replaceAll('urn:uuid:', '');
    final cached = _axCache[id];
    if (cached != null) return cached;

    final response = await http
      .get(Uri.parse(
        'https://nrc-digital-repository.canada.ca/eng/view/ax/?id=$id&dn=1',
      ))
      .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw Exception('Server responded with status code: ${response.statusCode}');
    }

    final document = xml.XmlDocument.parse(response.body);
    final result = <AxAnalyte>[];

    for (final analyte in document.findAllElements('analyte')) {
      // Direct children only so the <term>s under <amount> aren't picked up.
      final terms = analyte.getElement('name')?.findElements('term').toList() ?? [];
      var name = '';
      for (final t in terms) {
        if (t.getAttribute('xml:lag') == 'en') {
          name = t.innerText.trim();
          break;
        }
      }
      if (name.isEmpty && terms.isNotEmpty) name = terms.first.innerText.trim();
      if (name.isEmpty) continue;

      final keys = analyte
        .findElements('identifier')
        .where((e) => e.getAttribute('type') == 'InChIKey')
        .map((e) => e.innerText.trim().toUpperCase())
        .where((k) => k.isNotEmpty)
        .toSet();

      result.add(AxAnalyte(name: name, inchiKeys: keys));
    }

    _axCache[id] = result;
    return result;
  }

  /// Loads initial CRM data from the NRC Digital Repository.
  ///
  /// This method makes an HTTP GET request to the NRC repository's Atom feed
  /// to retrieve a list of CRM items. It parses the XML response and maps
  /// each 'entry' element to a [CrmItem] object.
  ///
  /// Throws an [Exception] if the server responds with a status code other than 200.
  /// Returns a [Future] that resolves to a [List] of [CrmItem] objects.
  Future<List<CrmItem>> loadInitialData() async {
    final response = await http
        .get(
          Uri.parse(
            'https://nrc-digital-repository.canada.ca/eng/search/atom/?q=*&fc=%2Bcn%3Acrm',
          ),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      final document = xml.XmlDocument.parse(response.body);
      // Skip the first entry as it often contains general feed information
      final items = document.findAllElements('entry').skip(1);

      return items
          .map((item) {
            final title = item.findElements('title').first.text;
            final name = title.split(':').first.trim();
            final summary = item.findElements('summary').first.text;
            final id = item.findElements('id').first.text;

            return CrmItem(title: title, name: name, summary: summary, id: id);
          })
          .where((item) => item.title.isNotEmpty)
          .toList();
    } else {
      throw Exception(
        'Server responded with status code: ${response.statusCode}',
      );
    }
  }

  /// Searches for CRM data in the NRC Digital Repository based on a given query.
  ///
  /// This method constructs a search URL with the provided [query], makes an
  /// HTTP GET request, and parses the XML response to return a list of matching [CrmItem]s.
  ///
  /// [query] The search string to filter CRM items.
  /// Throws an [Exception] if the server responds with a status code other than 200.
  /// Returns a [Future] that resolves to a [List] of [CrmItem] objects.
  Future<List<CrmItem>> searchCrm(String query) async {
    final encodedQuery = Uri.encodeComponent(query);
    final response = await http
        .get(
          Uri.parse(
            'https://nrc-digital-repository.canada.ca/eng/search/atom/?q=$encodedQuery&fc=%2Bcn%3Acrm',
          ),
        )
        .timeout(const Duration(seconds: 30)); //print('DEBUG (prints out query): $encodedQuery');
    if (response.statusCode == 200) {
      final document = xml.XmlDocument.parse(response.body);
      final items = document.findAllElements('entry');

      //print('DEBUG (prints out items): $items');

      return items
          .map((item) {
            final title = item.findElements('title').first.text;
            final name = title.split(':').first.trim();
            final summary = item.findElements('summary').first.text;
            final id = item.findElements('id').first.text;

            return CrmItem(title: title, name: name, summary: summary, id: id);
          })
          .where((item) => item.title.isNotEmpty)
          .toList();
    } else {
      throw Exception(
        'Server responded with status code: ${response.statusCode}',
      );
    }
  }

  /// Loads detailed information for a specific CRM item.
  ///
  /// This method takes a [CrmItem], formats its ID to construct a detail URL,
  /// makes an HTTP GET request to retrieve the HTML page, and then parses
  /// the HTML to extract detailed information such as title, summary, DOI link,
  /// publication date, and a list of analytes.
  ///
  /// [crmItem] The [CrmItem] for which to load details.
  /// Throws an [Exception] if the server responds with a status code other than 200.
  /// Returns a [Future] that resolves to a [CrmDetail] object.
  Future<CrmDetail> loadCrmDetail(CrmItem crmItem) async {
    final formattedId = crmItem.id.replaceAll('urn:uuid:', '');
    final url =
        'https://nrc-digital-repository.canada.ca/eng/view/object/?id=$formattedId';

    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      final htmlString = response.body;
      final document = parser.parse(htmlString);

      String title = crmItem.name;
      final titleElement = document.querySelector(
        'h1#wb-cont span.citation_title',
      );
      if (titleElement != null) {
        title = titleElement.text.trim();
      }

      List<Analyte> analytes = [];
      Element?
      analyteTable; // Made nullable to handle cases where it might not be found
      try {
        // Attempt to find the analyte table, trying two possible indices
        try {
          analyteTable = document.querySelectorAll(
            '.table-viewobject .table.table-condensed',
          )[1];
        } on RangeError {
          analyteTable = document.querySelectorAll(
            '.table-viewobject .table.table-condensed',
          )[0];
        }
        final rows = analyteTable.querySelectorAll('tbody tr');

        for (final row in rows) {
          final cells = row.querySelectorAll('td');
          if (cells.length >= 6) {
            analytes.add(
              Analyte(
                name: cells[0].text.trim(),
                quantity: cells[1].text.trim(),
                value: cells[2].text.trim(),
                uncertainty: cells[3].text.trim(),
                unit: cells[4].text.trim(),
                type: cells[5].text.trim(),
              ),
            );
          }
        }
      } on RangeError catch (_) {
        // If no analyte table is found, analytes list remains empty
        analytes = [];
      }

      final summaryText = document
          .querySelector('div.metadata-abstract span[itemprop="description"]')
          ?.text
          .trim();

      final doiLink = document
          .querySelector('a[itemprop="sameAs"]')
          ?.attributes['href'];

      final datePublished = document
          .querySelector('span[itemprop="datePublished"]')
          ?.text
          .trim();

      final mtype = document.querySelector('span[itemprop="description"]');
      if (mtype == null) {
        throw Exception('Material type not found in the document.');
      }
      return CrmDetail(
        title: title,
        summary: summaryText ?? 'No summary available',
        materialType: mtype.text,
        doi: doiLink,
        date: datePublished,
        analyteData: analytes,
      );
    } else {
      throw Exception(
        'Server responded with status code: ${response.statusCode}',
      );
    }
  }
}
