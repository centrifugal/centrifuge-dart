import 'dart:async';
import 'dart:convert';

import 'package:centrifuge/centrifuge.dart' as centrifuge;
import 'package:centrifuge/src/proto/client.pb.dart' as protocol;
import 'package:test/test.dart';

import 'fake_server.dart';

// An app may keep a client-side Subscription object for a channel that the
// server subscribes the connection to. While the object isn't subscribed, the
// channel's messages belong to the server-side subscription.

void main() {
  late FakeCentrifugoServer server;
  late centrifuge.Client client;
  late List<String> events;

  setUp(() async {
    server = FakeCentrifugoServer();
    await server.start();
    server.onCommand =
        (cmd) =>
            cmd.hasRpc()
                ? (protocol.Reply()
                  ..id = cmd.id
                  ..rpc = protocol.RPCResult())
                : null;
    client = centrifuge.createClient(
      server.url,
      centrifuge.ClientConfig(
        minReconnectDelay: const Duration(milliseconds: 1),
      ),
    );
    events = [];
    client.publication.listen((e) => events.add('pub ${utf8.decode(e.data)}'));
    client.join.listen((e) => events.add('join ${e.client}'));
    client.leave.listen((e) => events.add('leave ${e.client}'));
    client.unsubscribed.listen((e) => events.add('unsubscribed ${e.channel}'));
  });

  tearDown(() async {
    await client.close();
    await server.stop();
  });

  void push(void Function(protocol.Push push) fill) {
    final push = protocol.Push()..channel = 'news';
    fill(push);
    server.sendReply(protocol.Reply()..push = push);
  }

  void pushAll(String id) {
    final info = protocol.ClientInfo()..client = id;
    push((p) => p.pub = (protocol.Publication()..data = utf8.encode(id)));
    push((p) => p.join = (protocol.Join()..info = info));
    push((p) => p.leave = (protocol.Leave()..info = info));
    push((p) => p.unsubscribe = (protocol.Unsubscribe()..code = 2000));
  }

  /// Every push sent before has been handled when a call gets its reply.
  Future<void> handled() => client.rpc('ping', []);

  const all = ['pub a', 'join a', 'leave a', 'unsubscribed news'];

  Future<void> connectWithServerSub() async {
    server.connectResult =
        protocol.ConnectResult()
          ..client = 'fake-client'
          ..ping = 25
          ..subs['news'] = protocol.SubscribeResult();
    await client.connect();
    await client.ready();
  }

  test('beside a Subscription that was never subscribed', () async {
    final subscription = client.newSubscription('news');
    await connectWithServerSub();
    pushAll('a');
    await handled();
    expect(events, all);
    expect(subscription.state, centrifuge.SubscriptionState.unsubscribed);
  });

  test('beside a Subscription that is subscribing', () async {
    server.holdReply = (cmd) => cmd.hasSubscribe();
    final subscription = client.newSubscription('news');
    await connectWithServerSub();
    unawaited(subscription.subscribe()); // it waits for the held reply
    pushAll('a');
    await handled();
    expect(events, all);
    expect(subscription.state, centrifuge.SubscriptionState.subscribing);
  });

  test('go to the Subscription once it is subscribed', () async {
    final subscription = client.newSubscription('news');
    final own = <String>[];
    subscription.publication.listen((e) => own.add(utf8.decode(e.data)));
    await connectWithServerSub();
    await subscription.subscribe();
    await subscription.ready();
    push((p) => p.pub = (protocol.Publication()..data = utf8.encode('a')));
    await handled();
    expect(own, ['a']);
    expect(events, isEmpty);
  });
}
