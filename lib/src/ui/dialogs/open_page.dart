import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../text/app_strings.dart';
import 'app_confirm_dialog.dart' show showAppNotice;

/// Opens a page, and answers whether something did.
typedef PageOpener = Future<bool> Function(Uri page);

/// The system browser, not a view inside the app: Google refuses its
/// sign-in in an embedded view, and the file form needs one.
Future<bool> openInBrowser(Uri page) async {
  try {
    return await launchUrl(page, mode: LaunchMode.externalApplication);
  } on PlatformException {
    return false;
  }
}

/// Opens [page] through [open], and where nothing opens it, says so with
/// its address — without what it was asked with, which a person cannot type
/// over. A browser with no network says that itself.
Future<void> openPage(
  BuildContext context,
  Uri page, {
  PageOpener open = openInBrowser,
}) async {
  if (await open(page) || !context.mounted) {
    return;
  }
  await showAppNotice(
    context,
    title: AppText.strings.commonNotice,
    message: AppText.strings.pageNotOpened(
      '${page.origin}${page.path}',
    ),
  );
}
