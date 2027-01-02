import 'dart:convert';

import 'package:centrifuge/src/proto/client.pb.dart';
import 'package:protobuf/protobuf.dart';

abstract class CommandEncoder extends Converter<Command, List<int>> {}

abstract class ReplyDecoder extends Converter<List<int>, List<Reply>> {
  /// Adds to [replies] one by one: when it throws, those before the data that
  /// can't be decoded are there.
  @override
  List<Reply> convert(List<int> input, [List<Reply>? replies]);
}

class ProtobufCommandEncoder extends CommandEncoder {
  @override
  List<int> convert(Command input) {
    final commandData = input.writeToBuffer();

    return (CodedBufferWriter()
          ..writeInt32NoTag(commandData.length)
          ..writeRawBytes(commandData))
        .toBuffer();
  }
}

class ProtobufReplyDecoder extends ReplyDecoder {
  @override
  List<Reply> convert(List<int> input, [List<Reply>? replies]) {
    replies ??= <Reply>[];

    final reader = CodedBufferReader(input);
    while (!reader.isAtEnd()) {
      final reply = Reply();
      reader.readMessage(reply, ExtensionRegistry.EMPTY);
      replies.add(reply);
    }

    return replies;
  }
}

class JsonCommandEncoder extends CommandEncoder {
  @override
  List<int> convert(Command input) {
    return utf8.encode(input.writeToJson());
  }
}

class JsonReplyDecoder extends ReplyDecoder {
  @override
  List<Reply> convert(List<int> input, [List<Reply>? replies]) {
    replies ??= <Reply>[];

    final data = jsonDecode(utf8.decode(input)) as List<Map<String, dynamic>>;
    for (Map<String, dynamic> map in data) {
      final reply = Reply();
      reply.mergeFromJsonMap(map);
      replies.add(reply);
    }

    return replies;
  }
}
