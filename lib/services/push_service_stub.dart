import 'web_capabilities_types.dart';

class PushService {
  static Stream<void> get onPushClicked => const Stream.empty();

  static bool isTerminalPushStatus(String status) => isTerminalPushStatusResult(status);

  static Future<String> initializeAndSubscribe(String backendUrl) async {
    return 'OK_STUB';
  }
}
