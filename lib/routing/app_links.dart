import 'package:flutter/widgets.dart';
import 'package:venera_next/foundation/event_subscription.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:app_links/app_links.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/comic_details/comic_details.dart';

EventSubscription<Uri> createAppLinkSubscription() => EventSubscription(
  events: AppLinks().uriLinkStream,
  handle: (uri, isActive) async {
    await handleAppLink(uri, isActive: isActive);
  },
  onError: (error, stack) => Log.error('App links', error, stack),
);

Future<bool> handleAppLink(
  Uri uri, {
  bool Function()? isActive,
  Widget Function(String id, String sourceKey)? comicPageBuilder,
}) async {
  if (isActive?.call() == false) return false;
  for (var source in ComicSource.all()) {
    if (source.linkHandler != null) {
      if (source.linkHandler!.domains.contains(uri.host)) {
        var id = source.linkHandler!.linkToId(uri.toString());
        if (id != null) {
          return appNavigation.openExternal(
            () =>
                comicPageBuilder?.call(id, source.key) ??
                ComicPage(id: id, sourceKey: source.key),
            useMainNavigator: true,
            isActive: isActive,
            onError: (error, stack) => Log.error('App links', error, stack),
          );
        }
        return false;
      }
    }
  }
  return false;
}
