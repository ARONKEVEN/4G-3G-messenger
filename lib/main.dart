import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'crypto_service.dart';
import 'pin_lock.dart';

const String appVersion = '2.1.1';
const String githubRepo = 'ARONKEVEN/4G-3G-messenger';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await flutterLocalNotificationsPlugin.initialize(const InitializationSettings(android: androidInit));
  flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  runApp(const ChatChatApp());
}

class AppThemePreset {
  final String name;
  final Color bgTop, bgBottom, accent, myBubble;
  const AppThemePreset({required this.name, required this.bgTop, required this.bgBottom, required this.accent, required this.myBubble});
}

const List<AppThemePreset> themePresets = [
  AppThemePreset(name: 'Глубокий океан', bgTop: Color(0xFF0A244D), bgBottom: Color(0xFF040D1E), accent: Color(0xFF2B7FFF), myBubble: Color(0xFF1B5299)),
  AppThemePreset(name: 'Изумрудный шифр', bgTop: Color(0xFF0A362C), bgBottom: Color(0xFF041410), accent: Color(0xFF10B981), myBubble: Color(0xFF0F5E4B)),
  AppThemePreset(name: 'Тёмный аметист', bgTop: Color(0xFF261242), bgBottom: Color(0xFF0D061A), accent: Color(0xFF8B5CF6), myBubble: Color(0xFF4C2482)),
  AppThemePreset(name: 'Ночной графит', bgTop: Color(0xFF1E2229), bgBottom: Color(0xFF0B0D10), accent: Color(0xFF38BDF8), myBubble: Color(0xFF2C3545)),
];

class ServerPreset {
  final String label, host;
  final int port;
  const ServerPreset(this.label, this.host, this.port);
}

const List<ServerPreset> serverPresets = [
  ServerPreset('Mosquitto TLS (Зашифрован)', 'test.mosquitto.org', 8883),
  ServerPreset('HiveMQ TLS (Зашифрован)', 'broker.hivemq.com', 8883),
  ServerPreset('EMQX TLS (Зашифрован)', 'broker.emqx.io', 8883),
];

class Contact {
  final String id;
  String publicKey;
  String name, lastMessage, status;
  String? avatarPath;
  int lastTime, lastSeen;
  Contact({required this.id, required this.name, required this.publicKey, this.avatarPath, this.lastMessage = 'Защищённый канал создан', this.lastTime = 0, this.lastSeen = 0, this.status = 'offline'});

  Color get statusColor {
    if (DateTime.now().millisecondsSinceEpoch - lastSeen > 28000) return const Color(0xFF9CA3AF);
    if (status == 'tray') return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'publicKey': publicKey, 'avatarPath': avatarPath, 'lastMessage': lastMessage, 'lastTime': lastTime, 'lastSeen': lastSeen};
  factory Contact.fromJson(Map<String, dynamic> j) => Contact(id: j['id'], name: j['name'], publicKey: j['publicKey'], avatarPath: j['avatarPath'], lastMessage: j['lastMessage'] ?? '', lastTime: j['lastTime'] ?? 0, lastSeen: j['lastSeen'] ?? 0);
}

class ChatMessage {
  final String msgId, senderId, text;
  final int timestamp;
  final bool isMe;
  bool delivered;
  ChatMessage({required this.msgId, required this.senderId, required this.text, required this.timestamp, required this.isMe, this.delivered = false});
  Map<String, dynamic> toJson() => {'msgId': msgId, 'senderId': senderId, 'text': text, 'timestamp': timestamp, 'isMe': isMe, 'delivered': delivered};
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(msgId: j['msgId'] ?? '${j['timestamp']}', senderId: j['senderId'], text: j['text'], timestamp: j['timestamp'], isMe: j['isMe'], delivered: j['delivered'] ?? true);
}

class AcrylicBox extends StatelessWidget {
  final Widget child;
  final double borderRadius, opacity;
  final EdgeInsetsGeometry? padding;
  final bool isCircle;
  const AcrylicBox({super.key, required this.child, this.borderRadius = 22, this.padding, this.opacity = 0.12, this.isCircle = false});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(isCircle ? 999 : borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(opacity),
            shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: isCircle ? null : BorderRadius.circular(borderRadius),
            border: Border.all(color: Colors.white.withOpacity(0.15)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class ChatChatApp extends StatefulWidget {
  const ChatChatApp({super.key});
  @override
  State<ChatChatApp> createState() => _ChatChatAppState();
}

class _ChatChatAppState extends State<ChatChatApp> {
  int _themeIndex = 0;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() => _themeIndex = p.getInt('themeIndex') ?? 0));
  }
  @override
  Widget build(BuildContext context) {
    final preset = themePresets[_themeIndex];
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ChatChat',
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: preset.bgBottom, colorScheme: ColorScheme.dark(primary: preset.accent)),
      home: PinLockWrapper(
        accent: preset.accent,
        bgTop: preset.bgTop,
        bgBottom: preset.bgBottom,
        child: MainShell(preset: preset, themeIndex: _themeIndex, onThemeChanged: (i) async {
          final p = await SharedPreferences.getInstance();
          await p.setInt('themeIndex', i);
          setState(() => _themeIndex = i);
        }),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  final AppThemePreset preset;
  final int themeIndex;
  final ValueChanged<int> onThemeChanged;
  const MainShell({super.key, required this.preset, required this.themeIndex, required this.onThemeChanged});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  String _myId = '', _myName = 'user', _myPrivKey = '', _myPubKey = '';
  String _host = 'test.mosquitto.org';
  int _port = 8883;
  String? _myAvatarPath;
  String? _chatBgPath;
  double _fontSize = 15.0;
  String? _activeChatId;
  List<Contact> _contacts = [];
  final Map<String, List<ChatMessage>> _messages = {};
  final Map<String, SecretKey> _secretCache = {};
  final StreamController<String> _msgUpdateStream = StreamController<String>.broadcast();
  MqttServerClient? _client;
  bool _isConnected = false;
  bool _isForeground = true;
  Timer? _retryTimer;
  Timer? _presenceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initUser();
    _retryTimer = Timer.periodic(const Duration(seconds: 5), (_) => _flushOutbox());
    _presenceTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _sendHeartbeat();
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    _sendHeartbeat();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _presenceTimer?.cancel();
    _msgUpdateStream.close();
    _client?.disconnect();
    super.dispose();
  }

  Future<void> _showNotification(String title, String body) async {
    const androidDetails = AndroidNotificationDetails(
      'chatchat_msgs',
      'Сообщения ChatChat',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    );
    await flutterLocalNotificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      const NotificationDetails(android: androidDetails),
    );
  }

  void _sendHeartbeat() {
    if (!_isConnected) return;
    final st = _isForeground ? 'online' : 'tray';
    for (var c in _contacts) {
      unawaited(_sendPayload(c, {'type': 'ping', 'state': st}));
    }
  }

  Future<SecretKey> _getSecret(Contact contact) async {
    if (_secretCache.containsKey(contact.id)) return _secretCache[contact.id]!;
    final secret = await CryptoService.deriveSharedSecret(_myPrivKey, contact.publicKey);
    _secretCache[contact.id] = secret;
    return secret;
  }

  Future<void> _rotateMyKey() async {
    final newKeys = await CryptoService.generateIdentity();
    final newPriv = newKeys['privateKey']!;
    final newPub = newKeys['publicKey']!;
    for (var c in _contacts) {
      await _sendPayload(c, {'type': 'rekey', 'pub': newPub});
    }
    final prefs = await SharedPreferences.getInstance();
    await secureStorage.write(key: 'myPrivKey', value: newPriv);
    await prefs.setString('myPubKey', newPub);
    _secretCache.clear();
    setState(() {
      _myPrivKey = newPriv;
      _myPubKey = newPub;
    });
    for (var c in _contacts) {
      unawaited(_getSecret(c));
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ключ шифрования обновлён! Чаты сохранены.')),
      );
    }
  }

  Future<void> _initUser() async {
    final prefs = await SharedPreferences.getInstance();
    String? id = prefs.getString('myId');
    String? privKey = await secureStorage.read(key: 'myPrivKey');

    if (privKey == null && prefs.containsKey('myPrivKey')) {
      privKey = prefs.getString('myPrivKey');
      if (privKey != null) {
        await secureStorage.write(key: 'myPrivKey', value: privKey);
        await prefs.remove('myPrivKey');
      }
    }

    if (id == null || privKey == null) {
      final identity = await CryptoService.generateIdentity();
      id = identity['id']!;
      privKey = identity['privateKey']!;
      await prefs.setString('myId', id);
      await secureStorage.write(key: 'myPrivKey', value: privKey);
      await prefs.setString('myPubKey', identity['publicKey']!);
      await prefs.setString('myName', 'user');
    }
    final savedName = prefs.getString('myName');
    final savedHost = prefs.getString('serverHost');
    setState(() {
      _myId = id!;
      _myName = (savedName != null && savedName.trim().isNotEmpty) ? savedName.trim() : 'user';
      _myPrivKey = privKey!;
      _myPubKey = prefs.getString('myPubKey') ?? '';
      _myAvatarPath = prefs.getString('myAvatarPath');
      _chatBgPath = prefs.getString('chatBgPath');
      _fontSize = prefs.getDouble('fontSize') ?? 15.0;
      _host = (savedHost == null || savedHost == 'srv2.clusterfly.ru') ? 'test.mosquitto.org' : savedHost;
      _port = (savedHost == null || savedHost == 'srv2.clusterfly.ru') ? 8883 : (prefs.getInt('serverPort') ?? 8883);
    });
    final cStr = prefs.getString('contacts');
    if (cStr != null) _contacts = (jsonDecode(cStr) as List).map((e) => Contact.fromJson(e)).toList();
    for (var c in _contacts) {
      final mStr = prefs.getString('msgs_${c.id}');
      _messages[c.id] = mStr != null ? (jsonDecode(mStr) as List).map((e) => ChatMessage.fromJson(e)).toList() : [];
      unawaited(_getSecret(c));
    }
    setState(() {});
    _connectNetwork();
  }

  Future<void> _saveData([String? contactId]) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('contacts', jsonEncode(_contacts.map((e) => e.toJson()).toList()));
    if (contactId != null) {
      await prefs.setString('msgs_$contactId', jsonEncode((_messages[contactId] ?? []).map((e) => e.toJson()).toList()));
    }
  }

  Future<void> _flushOutbox() async {
    if (!_isConnected) {
      unawaited(_connectNetwork());
      return;
    }
    for (var c in _contacts) {
      final list = _messages[c.id] ?? [];
      for (var m in list) {
        if (m.isMe && !m.delivered) {
          unawaited(_sendPayload(c, {'type': 'text', 'msgId': m.msgId, 'text': m.text, 'nick': _myName}));
        }
      }
    }
  }

  Future<void> _connectNetwork() async {
    if (_myId.isEmpty) return;
    _client?.disconnect();
    if (mounted) setState(() => _isConnected = false);

    final client = MqttServerClient(_host, 'cc_${_myId}_${DateTime.now().millisecondsSinceEpoch}');
    client.port = _port;
    if (_port == 8883) {
      client.secure = true;
    }

    client.keepAlivePeriod = 15;
    client.connectTimeoutPeriod = 5000;
    client.autoReconnect = true;
    client.onConnected = () {
      if (mounted) setState(() => _isConnected = true);
      client.subscribe('chatchat/v1/inbox/$_myId', MqttQos.atLeastOnce);
      _sendHeartbeat();
      unawaited(_flushOutbox());
    };
    client.onDisconnected = () { if (mounted) setState(() => _isConnected = false); };

    try {
      await client.connect();
      _client = client;
      client.updates?.listen((c) async {
        final payload = MqttPublishPayload.bytesToStringAsString((c[0].payload as MqttPublishMessage).payload.message);
        try {
          final packet = jsonDecode(payload);
          final contact = _contacts.firstWhere((x) => x.id == packet['from']);
          final secret = await _getSecret(contact);
          final inner = jsonDecode(await CryptoService.decryptMessage(packet['data'], secret));

          if (inner['ts'] != null) {
            final diff = (DateTime.now().millisecondsSinceEpoch - (inner['ts'] as int)).abs();
            if (diff > 300000) return;
          }

          contact.lastSeen = DateTime.now().millisecondsSinceEpoch;
          if (inner['state'] != null) {
            contact.status = inner['state'];
          } else {
            contact.status = 'online';
          }

          if (inner['type'] == 'ping') {
            if (mounted) setState(() {});
            _msgUpdateStream.add(contact.id);
          } else if (inner['type'] == 'rekey' && inner['pub'] != null) {
            contact.publicKey = inner['pub'];
            _secretCache.remove(contact.id);
            unawaited(_getSecret(contact));
            _messages.putIfAbsent(contact.id, () => []).add(ChatMessage(
              msgId: 'sys_${DateTime.now().millisecondsSinceEpoch}',
              senderId: contact.id,
              text: '🔒 Собеседник обновил ключ шифрования',
              timestamp: DateTime.now().millisecondsSinceEpoch,
              isMe: false,
              delivered: true,
            ));
            unawaited(_saveData(contact.id));
            _msgUpdateStream.add(contact.id);
            if (mounted) setState(() {});
          } else if (inner['type'] == 'text') {
            final mId = inner['msgId'] ?? '${DateTime.now().millisecondsSinceEpoch}';
            unawaited(_sendPayload(contact, {'type': 'ack', 'msgId': mId}));
            final list = _messages.putIfAbsent(contact.id, () => []);
            if (!list.any((x) => x.msgId == mId)) {
              final msg = ChatMessage(msgId: mId, senderId: contact.id, text: inner['text'], timestamp: DateTime.now().millisecondsSinceEpoch, isMe: false, delivered: true);
              setState(() {
                list.add(msg);
                contact.lastMessage = inner['text'];
                contact.lastTime = msg.timestamp;
                if (inner['nick'] != null && inner['nick'].toString().trim().isNotEmpty) {
                  contact.name = inner['nick'].toString().trim();
                }
              });
              HapticFeedback.lightImpact();
              if (!_isForeground || _activeChatId != contact.id) {
                unawaited(_showNotification(contact.name, inner['text']));
              }
              _msgUpdateStream.add(contact.id);
              unawaited(_saveData(contact.id));
            }
          } else if (inner['type'] == 'ack' && inner['msgId'] != null) {
            final list = _messages[contact.id] ?? [];
            final idx = list.indexWhere((x) => x.msgId == inner['msgId']);
            if (idx != -1 && !list[idx].delivered) {
              setState(() => list[idx].delivered = true);
              _msgUpdateStream.add(contact.id);
              unawaited(_saveData(contact.id));
            }
          } else if (inner['type'] == 'nick' && inner['name'] != null) {
            final newNick = inner['name'].toString().trim();
            if (newNick.isNotEmpty) {
              setState(() => contact.name = newNick);
              _msgUpdateStream.add(contact.id);
              unawaited(_saveData());
            }
          } else if (inner['type'] == 'avatar' && inner['b64'] != null) {
            final dir = await getApplicationDocumentsDirectory();
            if (contact.avatarPath != null && File(contact.avatarPath!).existsSync()) {
              try { File(contact.avatarPath!).deleteSync(); } catch (_) {}
            }
            final file = File('${dir.path}/av_${contact.id}_${DateTime.now().millisecondsSinceEpoch}.jpg');
            await file.writeAsBytes(base64Decode(inner['b64']));
            setState(() => contact.avatarPath = file.path);
            _msgUpdateStream.add(contact.id);
            unawaited(_saveData());
          }
        } catch (_) {}
      });
    } catch (_) {}
  }

  Future<void> _sendPayload(Contact contact, Map<String, dynamic> inner) async {
    if (_client?.connectionStatus?.state != MqttConnectionState.connected) return;
    final payloadData = Map<String, dynamic>.from(inner)
      ..['ts'] = DateTime.now().millisecondsSinceEpoch;
    final secret = await _getSecret(contact);
    final enc = await CryptoService.encryptMessage(jsonEncode(payloadData), secret);
    final builder = MqttClientPayloadBuilder()..addString(jsonEncode({'from': _myId, 'data': enc}));
    _client!.publishMessage('chatchat/v1/inbox/${contact.id}', MqttQos.atLeastOnce, builder.payload!);
  }

  Future<void> _sendMessage(Contact contact, String text) async {
    if (text.trim().isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final mId = '${_myId}_$now';
    final msg = ChatMessage(msgId: mId, senderId: _myId, text: text.trim(), timestamp: now, isMe: true, delivered: false);
    setState(() {
      _messages.putIfAbsent(contact.id, () => []).add(msg);
      contact.lastMessage = text.trim();
      contact.lastTime = now;
    });
    unawaited(_saveData(contact.id));
    unawaited(_sendPayload(contact, {'type': 'text', 'msgId': mId, 'text': text.trim(), 'nick': _myName}));
  }

  Future<void> _pickAvatar() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final rawBytes = await picked.readAsBytes();
    final Uint8List? croppedBytes = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AvatarCropScreen(imageBytes: rawBytes, accentColor: widget.preset.accent)),
    );
    if (croppedBytes == null) return;
    final dir = await getApplicationDocumentsDirectory();
    if (_myAvatarPath != null && File(_myAvatarPath!).existsSync()) {
      try { File(_myAvatarPath!).deleteSync(); } catch (_) {}
    }
    final file = File('${dir.path}/my_av_${DateTime.now().millisecondsSinceEpoch}.jpg')..writeAsBytesSync(croppedBytes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('myAvatarPath', file.path);
    setState(() => _myAvatarPath = file.path);
    for (var c in _contacts) {
      unawaited(_sendPayload(c, {'type': 'avatar', 'b64': base64Encode(croppedBytes)}));
    }
  }

  Future<void> _pickChatWallpaper() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final dir = await getApplicationDocumentsDirectory();
    if (_chatBgPath != null && File(_chatBgPath!).existsSync()) {
      try { File(_chatBgPath!).deleteSync(); } catch (_) {}
    }
    final file = File('${dir.path}/bg_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await file.writeAsBytes(await picked.readAsBytes());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chatBgPath', file.path);
    setState(() => _chatBgPath = file.path);
  }

  Widget _avatar(String? path, String name, {double r = 26, Color? badgeColor}) {
    final base = (path != null && File(path).existsSync())
        ? CircleAvatar(key: ValueKey(path), radius: r, backgroundImage: FileImage(File(path)))
        : CircleAvatar(radius: r, backgroundColor: widget.preset.accent.withOpacity(0.3), child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: TextStyle(fontSize: r * 0.8, fontWeight: FontWeight.bold, color: Colors.white)));
    if (badgeColor == null) return base;
    final dotSize = r * 0.56;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        base,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: badgeColor,
              shape: BoxShape.circle,
              border: Border.all(color: widget.preset.bgBottom, width: 2.2),
            ),
          ),
        ),
      ],
    );
  }

  void _addDialog() {
    final ctrl = TextEditingController();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: widget.preset.bgTop,
      title: const Text('Добавить контакт'),
      content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'chatchat://add?data=...')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent), onPressed: () async {
          try {
            final raw = ctrl.text.trim();
            final b64 = Uri.parse(raw).queryParameters['data'] ?? raw;
            final d = jsonDecode(utf8.decode(base64Url.decode(b64)));
            final nc = Contact(id: d['id'], name: d['name'] ?? 'user', publicKey: d['pub']);
            if (!_contacts.any((c) => c.id == nc.id) && nc.id != _myId) {
              setState(() => _contacts.add(nc));
              unawaited(_getSecret(nc));
              await _saveData();
              unawaited(_sendPayload(nc, {'type': 'nick', 'name': _myName}));
              unawaited(_sendPayload(nc, {'type': 'ping', 'state': 'online'}));
              if (_myAvatarPath != null && File(_myAvatarPath!).existsSync()) {
                unawaited(_sendPayload(nc, {'type': 'avatar', 'b64': base64Encode(await File(_myAvatarPath!).readAsBytes())}));
              }
            }
            if (mounted) Navigator.pop(ctx);
          } catch (_) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Неверная ссылка')));
          }
        }, child: const Text('Добавить', style: TextStyle(color: Colors.white))),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [widget.preset.bgTop, widget.preset.bgBottom])),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: IndexedStack(index: _tabIndex, children: [_chatsTab(), _contactsTab(), _settingsTab()])),
        floatingActionButton: _tabIndex == 0 ? GestureDetector(onTap: _addDialog, child: AcrylicBox(isCircle: true, opacity: 0.18, padding: const EdgeInsets.all(16), child: const Icon(Icons.add, size: 28))) : null,
        bottomNavigationBar: AcrylicBox(borderRadius: 0, opacity: 0.1, child: BottomNavigationBar(
          backgroundColor: Colors.transparent, elevation: 0, currentIndex: _tabIndex, selectedItemColor: Colors.white, unselectedItemColor: Colors.white54,
          onTap: (i) => setState(() => _tabIndex = i),
          items: const [BottomNavigationBarItem(icon: Icon(Icons.chat_bubble), label: 'Chats'), BottomNavigationBarItem(icon: Icon(Icons.people), label: 'Contacts'), BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings')],
        )),
      ),
    );
  }

  Widget _chatsTab() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(padding: const EdgeInsets.fromLTRB(22, 18, 22, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(Icons.shield_moon_outlined, color: widget.preset.accent, size: 30),
      const SizedBox(height: 8),
      Row(children: [
        const Text('ChatChat', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        Icon(Icons.lock, size: 18, color: _isConnected ? const Color(0xFF22C55E) : Colors.amber),
        const SizedBox(width: 8),
        Text(_isConnected ? _host : 'Подключение...', style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.5))),
      ]),
    ])),
    Expanded(child: _contacts.isEmpty ? Center(child: Text('Нажмите + чтобы добавить контакт', style: TextStyle(color: Colors.white.withOpacity(0.6)))) : ListView.builder(
      itemCount: _contacts.length,
      itemBuilder: (ctx, i) {
        final c = _contacts[i];
        return InkWell(
          onTap: () {
            _activeChatId = c.id;
            Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(
              contact: c,
              messages: _messages[c.id] ?? [],
              preset: widget.preset,
              fontSize: _fontSize,
              chatBgPath: _chatBgPath,
              updateStream: _msgUpdateStream.stream,
              onSend: (t) => _sendMessage(c, t),
              onRename: (n) async { setState(() => c.name = n); await _saveData(); },
            ))).then((_) {
              _activeChatId = null;
              setState(() {});
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.06)))),
            child: Row(children: [
              _avatar(c.avatarPath, c.name, badgeColor: c.statusColor),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(c.lastMessage, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 13)),
              ])),
              Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: const Color(0xFF22C55E).withOpacity(0.18), shape: BoxShape.circle), child: const Icon(Icons.verified_user, color: Color(0xFF22C55E), size: 18)),
            ]),
          ),
        );
      },
    )),
  ]);

  Future<void> _checkUpdates() async {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Связь с сервером обновлений...')));
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final apiUrl = Uri.https('api.github.com', '/repos/$githubRepo/releases/latest');
      final req = await client.getUrl(apiUrl);
      req.headers.set('User-Agent', 'ChatChat-Android');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close();

      if (res.statusCode == 404) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Релизов пока нет на GitHub')));
        }
        return;
      }

      if (res.statusCode != 200) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка сервера: код ${res.statusCode}')));
        }
        return;
      }

      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      final latestTag = (data['tag_name'] ?? '').toString().replaceAll('v', '').trim();

      if (latestTag.isEmpty || latestTag == appVersion) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('У вас последняя версия v$appVersion')));
        }
        return;
      }

      final assets = (data['assets'] as List?) ?? [];
      final apkAsset = assets.firstWhere((a) => a['name'].toString().endsWith('.apk'), orElse: () => null);
      if (apkAsset == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('APK-файл ещё не прикреплён к релизу')));
        return;
      }

      final dlUrl = Uri.parse(apkAsset['browser_download_url'].toString());
      if (dlUrl.scheme != 'https' || (!dlUrl.host.endsWith('github.com') && !dlUrl.host.endsWith('githubusercontent.com'))) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Заблокирована небезопасная ссылка загрузки')));
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Найдена v$latestTag! Скачивание...'), duration: const Duration(seconds: 10)));
      }

      final dlReq = await client.getUrl(dlUrl);
      dlReq.headers.set('User-Agent', 'ChatChat-Android');
      final dlRes = await dlReq.close();

      if (dlRes.statusCode != 200) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка загрузки файла: ${dlRes.statusCode}')));
        return;
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/chatchat_$latestTag.apk');
      if (await file.exists()) await file.delete();

      final sink = file.openWrite();
      await dlRes.pipe(sink);
      await sink.flush();
      await sink.close();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Запуск установщика...')));
      }
      final result = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
      if (result.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось открыть APK: ${result.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Сбой сети: $e'), duration: const Duration(seconds: 6)));
      }
    } finally {
      client.close();
    }
  }

  Widget _contactsTab() => SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('Мой профиль', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    const SizedBox(height: 20),
    AcrylicBox(padding: const EdgeInsets.all(18), child: Column(children: [
      GestureDetector(onTap: _pickAvatar, child: Stack(alignment: Alignment.bottomRight, children: [_avatar(_myAvatarPath, _myName, r: 42), CircleAvatar(radius: 14, backgroundColor: widget.preset.accent, child: const Icon(Icons.camera_alt, size: 15, color: Colors.white))])),
      const SizedBox(height: 12),
      Text(_myName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
      const SizedBox(height: 4),
      Text('ID: $_myId', style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13)),
      const SizedBox(height: 4),
      Text('Ключ: ${_myPubKey.length > 10 ? _myPubKey.substring(0, 10) : _myPubKey}...', style: TextStyle(color: const Color(0xFF22C55E).withOpacity(0.8), fontSize: 12)),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () {
            final link = 'chatchat://add?data=${base64UrlEncode(utf8.encode(jsonEncode({'id': _myId, 'name': _myName, 'pub': _myPubKey})))}';
            Clipboard.setData(ClipboardData(text: link));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ссылка скопирована!')));
          },
          icon: const Icon(Icons.link, color: Colors.white), label: const Text('Моя ссылка', style: TextStyle(color: Colors.white)),
        )),
        const SizedBox(width: 10),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.white.withOpacity(0.12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () {
            final ctrl = TextEditingController(text: _myName);
            showDialog(context: context, builder: (ctx) => AlertDialog(backgroundColor: widget.preset.bgTop, title: const Text('Сменить ник'), content: TextField(controller: ctrl), actions: [ElevatedButton(onPressed: () async {
              final val = ctrl.text.trim();
              if (val.isNotEmpty) {
                final p = await SharedPreferences.getInstance();
                await p.setString('myName', val);
                setState(() => _myName = val);
                for (var c in _contacts) { unawaited(_sendPayload(c, {'type': 'nick', 'name': val})); }
              }
              if (mounted) Navigator.pop(ctx);
            }, child: const Text('ОК'))]));
          },
          child: const Icon(Icons.edit, color: Colors.white),
        ),
      ]),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(side: BorderSide(color: Colors.white.withOpacity(0.2)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: _rotateMyKey,
          icon: const Icon(Icons.vpn_key, color: Colors.amber, size: 18),
          label: const Text('Перегенерировать ключ шифрования', style: TextStyle(color: Colors.white, fontSize: 13)),
        ),
      ),
    ])),
  ]));

  Widget _settingsTab() => SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('Сервер и порт', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    ...serverPresets.map((s) {
      final active = _host == s.host && _port == s.port;
      return Padding(padding: const EdgeInsets.only(bottom: 8), child: GestureDetector(
        onTap: () async {
          final p = await SharedPreferences.getInstance();
          await p.setString('serverHost', s.host);
          await p.setInt('serverPort', s.port);
          setState(() { _host = s.host; _port = s.port; });
          unawaited(_connectNetwork());
        },
        child: AcrylicBox(padding: const EdgeInsets.all(14), opacity: active ? 0.22 : 0.1, child: Row(children: [
          Icon(Icons.dns, color: active ? const Color(0xFF22C55E) : Colors.white54, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text('${s.label}
${s.host}:${s.port}', style: const TextStyle(fontSize: 13))),
          if (active) const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 20),
        ])),
      ));
    }),
    ElevatedButton.icon(
      style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      onPressed: () {
        final hCtrl = TextEditingController(text: _host);
        final pCtrl = TextEditingController(text: '$_port');
        showDialog(context: context, builder: (ctx) => AlertDialog(
          backgroundColor: widget.preset.bgTop,
          title: const Text('Свой сервер и порт'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: hCtrl, decoration: const InputDecoration(labelText: 'Адрес (Host)')),
            TextField(controller: pCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Порт (Port)')),
          ]),
          actions: [ElevatedButton(onPressed: () async {
            final h = hCtrl.text.trim();
            final pt = int.tryParse(pCtrl.text.trim()) ?? 1883;
            if (h.isNotEmpty) {
              final p = await SharedPreferences.getInstance();
              await p.setString('serverHost', h);
              await p.setInt('serverPort', pt);
              setState(() { _host = h; _port = pt; });
              unawaited(_connectNetwork());
            }
            if (mounted) Navigator.pop(ctx);
          }, child: const Text('Подключить'))],
        ));
      },
      icon: const Icon(Icons.tune, color: Colors.white),
      label: const Text('Указать вручную', style: TextStyle(color: Colors.white)),
    ),
    const SizedBox(height: 24),
    const Text('Личная косметика', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    AcrylicBox(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Размер шрифта в чате: ${_fontSize.round()}', style: const TextStyle(fontSize: 14)),
      Slider(
        value: _fontSize,
        min: 12,
        max: 22,
        divisions: 10,
        activeColor: widget.preset.accent,
        onChanged: (v) async {
          setState(() => _fontSize = v);
          final p = await SharedPreferences.getInstance();
          await p.setDouble('fontSize', v);
        },
      ),
      Text('Пример текста сообщения', style: TextStyle(fontSize: _fontSize, color: Colors.white70)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: _pickChatWallpaper,
          icon: const Icon(Icons.wallpaper, color: Colors.white, size: 18),
          label: const Text('Обои чата', style: TextStyle(color: Colors.white)),
        )),
        if (_chatBgPath != null) ...[
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            onPressed: () async {
              final p = await SharedPreferences.getInstance();
              await p.remove('chatBgPath');
              setState(() => _chatBgPath = null);
            },
          ),
        ],
      ]),
    ])),
    const SizedBox(height: 24),
    const Text('Цвета мессенджера', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    ...List.generate(themePresets.length, (i) => Padding(padding: const EdgeInsets.only(bottom: 10), child: GestureDetector(
      onTap: () => widget.onThemeChanged(i),
      child: AcrylicBox(padding: const EdgeInsets.all(14), opacity: i == widget.themeIndex ? 0.22 : 0.1, child: Row(children: [
        CircleAvatar(backgroundColor: themePresets[i].accent, radius: 14),
        const SizedBox(width: 14),
        Expanded(child: Text(themePresets[i].name, style: const TextStyle(fontSize: 15))),
        if (i == widget.themeIndex) const Icon(Icons.check_circle, color: Color(0xFF22C55E)),
      ])),
    ))),
    const SizedBox(height: 24),
    const Text('Безопасность', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    AcrylicBox(padding: const EdgeInsets.all(14), child: Row(children: [
      const Expanded(child: Text('ПИН-код на вход (4 цифры)', style: TextStyle(fontSize: 15))),
      ElevatedButton(
        style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: () {
          final ctrl = TextEditingController();
          showDialog(context: context, builder: (ctx) => AlertDialog(
            backgroundColor: widget.preset.bgTop,
            title: const Text('Новый ПИН-код'),
            content: TextField(controller: ctrl, maxLength: 4, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '4 цифры (пусто — отключить)')),
            actions: [ElevatedButton(onPressed: () async {
              final val = ctrl.text.trim();
              if (val.length == 4 && int.tryParse(val) != null) {
                await secureStorage.write(key: 'appPin', value: val);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ПИН-код установлен!')));
              } else {
                await secureStorage.delete(key: 'appPin');
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ПИН-код отключён')));
              }
              if (mounted) Navigator.pop(ctx);
            }, child: const Text('Сохранить'))],
          ));
        },
        child: const Text('Настроить', style: TextStyle(color: Colors.white)),
      ),
    ])),
    const SizedBox(height: 24),
    const Text('Обновления', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    AcrylicBox(padding: const EdgeInsets.all(14), child: Row(children: [
      Expanded(child: Text('Версия: v$appVersion', style: const TextStyle(fontSize: 15))),
      ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: widget.preset.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: _checkUpdates,
        icon: const Icon(Icons.system_update, color: Colors.white, size: 18),
        label: const Text('Проверить', style: TextStyle(color: Colors.white)),
      ),
    ])),
  ]));
}

class AvatarCropScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final Color accentColor;
  const AvatarCropScreen({super.key, required this.imageBytes, required this.accentColor});
  @override
  State<AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<AvatarCropScreen> {
  final TransformationController _transformCtrl = TransformationController();
  img.Image? _decoded;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _decoded = img.decodeImage(widget.imageBytes);
  }

  Future<void> _cropAndReturn() async {
    if (_decoded == null || _saving) return;
    setState(() => _saving = true);
    const double viewSize = 280;
    final matrix = _transformCtrl.value;
    final scale = matrix.getMaxScaleOnAxis();
    final tx = matrix.getTranslation().x;
    final ty = matrix.getTranslation().y;
    final w = _decoded!.width.toDouble();
    final h = _decoded!.height.toDouble();
    final baseScale = math.max(viewSize / w, viewSize / h);
    final offX = (viewSize - w * baseScale) / 2;
    final offY = (viewSize - h * baseScale) / 2;
    int cropX = ((-tx / scale - offX) / baseScale).round().clamp(0, _decoded!.width - 1);
    int cropY = ((-ty / scale - offY) / baseScale).round().clamp(0, _decoded!.height - 1);
    int cropSize = (viewSize / (baseScale * scale)).round().clamp(1, math.min(_decoded!.width - cropX, _decoded!.height - cropY));
    final cropped = img.copyCrop(_decoded!, x: cropX, y: cropY, width: cropSize, height: cropSize);
    final jpg = Uint8List.fromList(img.encodeJpg(img.copyResize(cropped, width: 160, height: 160), quality: 78));
    if (mounted) Navigator.pop(context, jpg);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: const Text('Область фото'), actions: [IconButton(icon: Icon(Icons.check, color: widget.accentColor, size: 28), onPressed: _cropAndReturn)]),
      body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('Двигайте и приближайте фото', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 24),
        ClipOval(child: Container(
          width: 280, height: 280,
          decoration: BoxDecoration(border: Border.all(color: widget.accentColor, width: 2), shape: BoxShape.circle),
          child: InteractiveViewer(transformationController: _transformCtrl, minScale: 1.0, maxScale: 5.0, boundaryMargin: const EdgeInsets.all(200), child: Image.memory(widget.imageBytes, width: 280, height: 280, fit: BoxFit.cover)),
        )),
      ])),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final Contact contact;
  final List<ChatMessage> messages;
  final AppThemePreset preset;
  final double fontSize;
  final String? chatBgPath;
  final Stream<String> updateStream;
  final Future<void> Function(String) onSend;
  final Future<void> Function(String) onRename;
  const ChatScreen({super.key, required this.contact, required this.messages, required this.preset, required this.fontSize, this.chatBgPath, required this.updateStream, required this.onSend, required this.onRename});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl = TextEditingController();
  StreamSubscription<String>? _sub;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    _sub = widget.updateStream.listen((id) { if (id == widget.contact.id && mounted) setState(() {}); });
    _statusTimer = Timer.periodic(const Duration(seconds: 10), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _statusTimer?.cancel();
    super.dispose();
  }

  Widget _chatAvatar(double r) {
    final base = (widget.contact.avatarPath != null && File(widget.contact.avatarPath!).existsSync())
        ? CircleAvatar(key: ValueKey(widget.contact.avatarPath), radius: r, backgroundImage: FileImage(File(widget.contact.avatarPath!)))
        : CircleAvatar(radius: r, backgroundColor: widget.preset.accent.withOpacity(0.4), child: Text(widget.contact.name[0].toUpperCase(), style: TextStyle(fontSize: r * 0.75, fontWeight: FontWeight.bold)));
    final dot = r * 0.56;
    return Stack(clipBehavior: Clip.none, children: [
      base,
      Positioned(right: -1, bottom: -1, child: Container(width: dot, height: dot, decoration: BoxDecoration(color: widget.contact.statusColor, shape: BoxShape.circle, border: Border.all(color: widget.preset.bgBottom, width: 2)))),
    ]);
  }

  void _roundProfile() => showDialog(context: context, builder: (_) => Dialog(
    backgroundColor: Colors.transparent,
    child: AcrylicBox(isCircle: true, opacity: 0.22, padding: const EdgeInsets.all(24), child: SizedBox(width: 250, height: 250, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      _chatAvatar(44),
      const SizedBox(height: 10),
      Text(widget.contact.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      Text(widget.contact.id, style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.7))),
      const SizedBox(height: 6),
      const Text('ChaCha20 E2EE', style: TextStyle(fontSize: 11, color: Color(0xFF22C55E))),
    ]))),
  ));

  @override
  Widget build(BuildContext context) {
    final hasBg = widget.chatBgPath != null && File(widget.chatBgPath!).existsSync();
    return Container(
      decoration: hasBg
          ? BoxDecoration(image: DecorationImage(image: FileImage(File(widget.chatBgPath!)), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.35), BlendMode.darken)))
          : BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [widget.preset.bgTop, widget.preset.bgBottom])),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.black.withOpacity(0.25), elevation: 0,
          title: GestureDetector(onTap: _roundProfile, child: Row(children: [
            _chatAvatar(18),
            const SizedBox(width: 12),
            Text(widget.contact.name, style: const TextStyle(fontSize: 18)),
          ])),
          actions: [Padding(padding: const EdgeInsets.only(right: 12), child: GestureDetector(
            onTap: () => showModalBottomSheet(context: context, backgroundColor: Colors.transparent, builder: (ctx) => AcrylicBox(borderRadius: 24, opacity: 0.2, padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.person), title: const Text('Круглый профиль'), onTap: () { Navigator.pop(ctx); _roundProfile(); }),
              ListTile(leading: const Icon(Icons.edit), title: const Text('Переименовать'), onTap: () {
                Navigator.pop(ctx);
                final c = TextEditingController(text: widget.contact.name);
                showDialog(context: context, builder: (d) => AlertDialog(backgroundColor: widget.preset.bgTop, title: const Text('Имя'), content: TextField(controller: c), actions: [ElevatedButton(onPressed: () async { await widget.onRename(c.text.trim()); if (mounted) { setState(() {}); Navigator.pop(d); } }, child: const Text('ОК'))]));
              }),
            ]))),
            child: AcrylicBox(isCircle: true, opacity: 0.16, padding: const EdgeInsets.all(10), child: const Icon(Icons.more_horiz, size: 22)),
          ))],
        ),
        body: Column(children: [
          Expanded(child: ListView.builder(padding: const EdgeInsets.all(16), itemCount: widget.messages.length, itemBuilder: (ctx, i) {
            final m = widget.messages[i];
            return Align(alignment: m.isMe ? Alignment.centerRight : Alignment.centerLeft, child: Container(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
              decoration: BoxDecoration(color: m.isMe ? widget.preset.myBubble.withOpacity(0.92) : Colors.black.withOpacity(0.45), borderRadius: BorderRadius.circular(18)),
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Flexible(child: Text(m.text, style: TextStyle(fontSize: widget.fontSize))),
                if (m.isMe) ...[
                  const SizedBox(width: 6),
                  Icon(m.delivered ? Icons.done_all : Icons.schedule, size: 14, color: m.delivered ? const Color(0xFF22C55E) : Colors.white54),
                ],
              ]),
            ));
          })),
          Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 14), child: AcrylicBox(borderRadius: 28, opacity: 0.18, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Row(children: [
            Expanded(child: TextField(controller: _ctrl, style: TextStyle(fontSize: widget.fontSize), decoration: const InputDecoration(hintText: 'Сообщение...', border: InputBorder.none))),
            IconButton(icon: Icon(Icons.send_rounded, color: widget.preset.accent), onPressed: () async { final t = _ctrl.text; _ctrl.clear(); await widget.onSend(t); if (mounted) setState(() {}); }),
          ]))),
        ]),
      ),
    );
  }
}
