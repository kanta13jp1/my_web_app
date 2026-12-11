import 'package:web/web.dart' as web;

String currentDocumentReferrer() {
  try {
    return web.document.referrer;
  } catch (_) {
    return '';
  }
}
