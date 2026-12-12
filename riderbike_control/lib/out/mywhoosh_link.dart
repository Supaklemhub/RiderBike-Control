// RiderBike Control — sortie « MyWhoosh Link ».
//
// Adapté de BikeControl, lib/bluetooth/devices/mywhoosh/link.dart
// (version GPL d'avant février 2026) — Copyright (C) Jonas Bark, GPL v3.
// MyWhoosh se connecte en TCP au port 21587 du téléphone ; chaque commande
// est une ligne JSON.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/hub.dart';
import '../core/log.dart';

class MyWhooshLink implements Output {
  MyWhooshLink(this.log, this.onChange);

  static const port = 21587;
  final AppLog log;
  final void Function() onChange;

  ServerSocket? _server;
  bool verbose = false;
  final Map<String, int> _seen = {};
  Socket? _client;
  String? clientAddress;

  @override
  String get name => 'MyWhoosh';

  bool get isRunning => _server != null;

  @override
  bool get isClientConnected => _client != null;

  Future<void> start() async {
    if (_server != null) return;
    try {
      _server = await ServerSocket.bind(InternetAddress.anyIPv6, port, shared: true, v6Only: false);
    } catch (e) {
      log.add('MyWhoosh Link : impossible d\'ouvrir le port $port ($e)');
      _server = null;
      onChange();
      return;
    }
    log.add('MyWhoosh Link : en attente de MyWhoosh sur le port $port');
    _server!.listen(_onClient, onError: (Object e) => log.add('MyWhoosh Link : erreur serveur $e'));
    onChange();
  }

  void _onClient(Socket socket) {
    // Une seule appli à la fois : la nouvelle connexion remplace l'ancienne.
    final previous = _client;
    _client = socket;
    clientAddress = socket.remoteAddress.address.replaceFirst('::ffff:', '');
    socket.setOption(SocketOption.tcpNoDelay, true);
    _seen.clear();
    log.add('MyWhoosh connecté ($clientAddress)');
    onChange();
    previous?.destroy();
    socket.listen(
      (data) {
        String text;
        try {
          text = utf8.decode(data, allowMalformed: true).trim();
        } catch (_) {
          text = '${data.length} octets';
        }
        if (text.isEmpty) return;
        if (verbose) {
          log.add('MyWhoosh → $text');
          return;
        }
        // MyWhoosh répète ses demandes chaque seconde : une ligne par type.
        final types = RegExp(r'"connectAppSendMessageType"\s*:\s*"([^"]*)"').allMatches(text).map((m) => m.group(1)!);
        for (final t in types.isEmpty ? ['message'] : types) {
          final n = (_seen[t] ?? 0) + 1;
          _seen[t] = n;
          if (n == 1) log.add('MyWhoosh → $t (suivants masqués, voir « Trames détaillées »)');
        }
      },
      onDone: () => _lost(socket),
      onError: (Object e) => _lost(socket, e),
      cancelOnError: true,
    );
  }

  void _lost(Socket socket, [Object? error]) {
    if (!identical(_client, socket)) return;
    _client = null;
    clientAddress = null;
    log.add('MyWhoosh déconnecté${error != null ? ' ($error)' : ''}');
    onChange();
  }

  Future<void> stop() async {
    _client?.destroy();
    _client = null;
    await _server?.close();
    _server = null;
    log.add('MyWhoosh Link arrêté');
    onChange();
  }

  /// Commande JSON pour une action, ou null si MyWhoosh ne la connaît pas.
  static Map<String, Object>? commandFor(RbAction action, {required bool down}) {
    Map<String, Object> controls(Map<String, String> c) => {'MessageType': 'Controls', 'InGameControls': c};
    switch (action) {
      case RbAction.shiftUp:
        return down ? controls({'GearShifting': '1'}) : null;
      case RbAction.shiftDown:
        return down ? controls({'GearShifting': '-1'}) : null;
      case RbAction.steerLeft:
      case RbAction.left:
        return controls({'Steering': down ? '-1' : '0'});
      case RbAction.steerRight:
      case RbAction.right:
        return controls({'Steering': down ? '1' : '0'});
      case RbAction.uturn:
        return down ? controls({'UTurn': 'true'}) : null;
      default:
        return null;
    }
  }

  @override
  Future<void> send(RbAction action, {required bool down}) async {
    final cmd = commandFor(action, down: down);
    final client = _client;
    if (cmd == null || client == null) return;
    final line = jsonEncode(cmd);
    client.write('$line\n');
    await client.flush();
  }
}
