import 'package:web/web.dart' as web;

/// Removes Paystack / Flutterwave callback query parameters (`?reference=...`, `?trxref=...`,
/// `?transaction_id=...`) from the browser address bar without reloading the page.
void clearCheckoutQueryParams() {
  try {
    final cleanUrl = '${web.window.location.origin}${web.window.location.pathname}';
    web.window.history.replaceState(null, '', cleanUrl);
  } catch (_) {}
}
