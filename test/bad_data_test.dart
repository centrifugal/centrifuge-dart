import 'dart:convert';

import 'package:centrifuge/centrifuge.dart' as centrifuge;
import 'package:centrifuge/src/proto/client.pb.dart' as protocol;
import 'package:test/test.dart';

import 'fake_server.dart';

// Data that can't be decoded, usually the login page of a public network: the
// client tells the application and reconnects, and the delay grows while
// connections keep ending this way.
void main() {
  final page = utf8.encode('<html>Please log in</html>');
  late FakeCentrifugoServer server;
  late centrifuge.Client client;
  late List<String> events;

  setUp(() async {
    server = FakeCentrifugoServer();
    await server.start();
  });

  tearDown(() async {
    await client.close();
    await server.stop();
  });

  void create(Duration minDelay, Duration maxDelay) {
    client = centrifuge.createClient(
      server.url,
      centrifuge.ClientConfig(
        minReconnectDelay: minDelay,
        maxReconnectDelay: maxDelay,
      ),
    );
    events = [];
    client.connecting.listen((e) => events.add('connecting ${e.code}'));
    client.connected.listen((_) => events.add('connected'));
    client.error.listen((_) => events.add('error'));
    client.message.listen((e) => events.add('message ${utf8.decode(e.data)}'));
  }

  protocol.Reply message(String text) =>
      protocol.Reply()
        ..push =
            (protocol.Push()
              ..message = (protocol.Message()..data = utf8.encode(text)));

  test('messages before it are handled, those after it are not', () async {
    create(const Duration(milliseconds: 1), const Duration(milliseconds: 10));
    await client.connect();
    await client.ready();
    final before = message('before').writeToBuffer();
    server.sendBytes([before.length, ...before, ...page]);
    server.sendReply(message('after'));
    for (
      var i = 0;
      i < 300 && events.where((e) => e == 'connected').length < 2;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(events, [
      'connecting 0',
      'connected',
      'message before',
      'error',
      'connecting 1',
      'connected',
    ]);
  });

  // A faulty server may send it after every connect, which alone starts the
  // delay from the minimum.
  test('the delay grows while connections end this way', () async {
    create(const Duration(milliseconds: 20), const Duration(seconds: 30));
    var connects = 0;
    client.connected.listen((_) {
      connects++;
      server.sendBytes(page);
    });
    await client.connect();
    await Future<void>.delayed(const Duration(seconds: 2));
    // About 50 or more with a delay that doesn't grow.
    expect(connects, inInclusiveRange(2, 20));
  });
}
