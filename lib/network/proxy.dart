import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:flutter/services.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/extensions.dart';

String? _cachedProxy;
String? _cachedConfiguration;

DateTime? _cachedProxyTime;

Future<String?> getProxy() async {
  final configuration = GlobalPreferenceStore(
    appdata.settings,
  ).read(NetworkPreferences.proxy);
  if (_cachedConfiguration == configuration &&
      _cachedProxyTime != null &&
      DateTime.now().difference(_cachedProxyTime!).inSeconds < 1) {
    return _cachedProxy;
  }
  String? proxy = await _getProxy(configuration);
  _cachedProxy = proxy;
  _cachedConfiguration = configuration;
  _cachedProxyTime = DateTime.now();
  return proxy;
}

Future<String?> _getProxy(String configured) async {
  if (configured.removeAllBlank == "direct") {
    return null;
  }
  if (configured != "system") return configured;

  String res;
  if (!App.isLinux) {
    const channel = MethodChannel("venera/method_channel");
    try {
      res = await channel.invokeMethod("getProxy");
    } catch (e) {
      return null;
    }
  } else {
    res = "No Proxy";
  }
  if (res == "No Proxy") return null;

  if (res.contains(";")) {
    var proxies = res.split(";");
    for (String proxy in proxies) {
      proxy = proxy.removeAllBlank;
      if (proxy.startsWith('https=')) {
        return proxy.substring(6);
      }
    }
  }

  final RegExp regex = RegExp(
    r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}:\d+$',
    caseSensitive: false,
    multiLine: false,
  );
  if (!regex.hasMatch(res)) {
    return null;
  }

  return res;
}
