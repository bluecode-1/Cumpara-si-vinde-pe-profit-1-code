import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'link_opener.g.dart';

/// Opens a web page outside the app.
abstract interface class LinkOpener {
  /// Opens [url] in the browser. Returns `false` when it could not be
  /// opened; never throws.
  Future<bool> open(String url);
}

/// [LinkOpener] on `url_launcher`, always in the external browser, so the
/// legal documents are read in a context the user already trusts.
final class UrlLauncherLinkOpener implements LinkOpener {
  const UrlLauncherLinkOpener();

  @override
  Future<bool> open(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      return false;
    }
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }
}

@Riverpod(keepAlive: true)
LinkOpener linkOpener(Ref ref) => const UrlLauncherLinkOpener();
