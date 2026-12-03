import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:venera_next/features/search/search.dart';
import 'package:venera_next/foundation/event_subscription.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/routing/app_navigation.dart';

/// A caller-owned stream binding. Awaited navigation checks cannot outlive it.
EventSubscription<Object?> createTextShareSubscription() => EventSubscription(
  events: const EventChannel('venera/text_share').receiveBroadcastStream(),
  handle: (event, isActive) async {
    await handleTextShare(event, isActive: isActive);
  },
  onError: (error, stack) => Log.error('Text share', error, stack),
);

Future<bool> handleTextShare(
  Object? event, {
  bool Function()? isActive,
  Widget Function(String keyword)? searchPageBuilder,
}) async {
  if (event is! String || event.trim().isEmpty) return false;
  return appNavigation.openExternal(
    () =>
        searchPageBuilder?.call(event) ?? AggregatedSearchPage(keyword: event),
    useMainNavigator: false,
    isActive: isActive,
    onError: (error, stack) => Log.error('Text share', error, stack),
  );
}
