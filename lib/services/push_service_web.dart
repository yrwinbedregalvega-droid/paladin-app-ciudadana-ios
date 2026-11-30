import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'citizen_auth_service.dart';
import 'web_capabilities_types.dart';

@JS('requestPushPermission')
external JSPromise<JSAny?> _requestPushPermission();

@JS('onPushClickedFromJS')
external set _onPushClickedFromJS(JSFunction callback);

class PushService {
  static final _pushClickedController = StreamController<void>.broadcast();
  static Stream<void> get onPushClicked => _pushClickedController.stream;

  static bool isTerminalPushStatus(String status) => isTerminalPushStatusResult(status);

  static void _handlePushClickedFromJS() {
    _pushClickedController.add(null);
  }

  static Future<String> initializeAndSubscribe(String backendUrl) async {
    try {
      // Registrar el callback global para cuando se haga clic en la notificación
      _onPushClickedFromJS = _handlePushClickedFromJS.toJS;

      final JSAny? rawResult = await _requestPushPermission().toDart;

      if (rawResult != null && rawResult.isA<JSString>()) {
        final String result = (rawResult as JSString).toDart;
        if (result == 'UNSUPPORTED_IOS_TAB' || result == 'UNSUPPORTED' || result == 'DENIED') {
          return result;
        }
        if (result.startsWith('ERROR:')) {
          return result;
        }

        final subscription = jsonDecode(result);
        final response = await CitizenAuthService().authorizedPost(
          backendUrl,
          '/api/subscribe',
          {
            'subscription': subscription,
            'unitId': null,
          },
        );

        if (response.statusCode == 201 || response.statusCode == 200) {
          return 'OK';
        } else {
          return 'ERROR: HTTP ${response.statusCode}';
        }
      }
      return 'UNSUPPORTED';
    } catch (e) {
      return 'ERROR: $e';
    }
  }
}
