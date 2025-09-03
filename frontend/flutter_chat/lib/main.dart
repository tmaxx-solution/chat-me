import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const ChatApp());
}

class ChatApp extends StatelessWidget {
  const ChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chat-Me',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const ChatHomePage(),
    );
  }
}

class ChatHomePage extends StatefulWidget {
  const ChatHomePage({super.key});

  @override
  State<ChatHomePage> createState() => _ChatHomePageState();
}

class _ChatHomePageState extends State<ChatHomePage> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();
  final List<_ChatMessage> _messages = [];
  final ScrollController _listController = ScrollController();

  // Private conversations storage and streams per peer
  final Map<String, List<_ChatMessage>> _privateConversations = {};
  final Map<String, StreamController<_ChatMessage>> _pmStreams = {};
  // Unread private messages per user
  final Map<String, int> _unreadCounts = {};

  WebSocketChannel? _channel;
  bool _connecting = false;
  String? _currentUser;

  // Bottom nav state
  int _tabIndex = 0; // 0 = Chat, 1 = Users
  List<String> _users = [];
  String? _baseHttp; // derived from ws url, e.g., http://host:port
  String? _activePrivateWith; // when set, main chat shows private conversation with this user

  @override
  void dispose() {
    _channel?.sink.close();
    _usernameController.dispose();
    _messageController.dispose();
    _listController.dispose();
    super.dispose();
  }

  void _connect() async {
    final name = _usernameController.text.trim();
    if (name.isEmpty) {
      _showSnack('Please enter a username');
      return;
    }

    setState(() => _connecting = true);

    try {
      // NOTE: Adjust host as needed for your environment
      // For local/dev you can use:
      // - Android emulator: ws://10.0.2.2:8080/ws/chat?username=...
      // - Web/desktop locally: ws://localhost:8080/ws/chat?username=...
      // For Heroku (HTTPS), use secure WebSocket (wss://):
      final uri = Uri.parse('wss://chat-me-test-290a309379ed.herokuapp.com/ws/chat?username='
          '${Uri.encodeQueryComponent(name)}');
      final channel = WebSocketChannel.connect(uri);

      // derive base HTTP URL from WS URL
      final scheme = uri.scheme == 'wss' ? 'https' : 'http';
      final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      final baseHttp = '$scheme://$authority';

      setState(() {
        _channel = channel;
        _connecting = false;
        _currentUser = name;
        _baseHttp = baseHttp;
      });

      // Auto-load users once connected (especially if Users tab is active)
      if (_tabIndex == 1) {
        await _loadUsers();
      } else {
        // Preload once so switching to Users is instant
        _loadUsers();
      }

      channel.stream.listen((event) {
        try {
          final obj = jsonDecode(event as String) as Map<String, dynamic>;
          final isPrivate = (obj['private'] == true);
          final to = obj['to'] as String?;
          final msg = _ChatMessage(
            username: obj['username'] as String? ?? 'Unknown',
            content: obj['content'] as String? ?? '',
            timestamp: DateTime.fromMillisecondsSinceEpoch(
                (obj['timestamp'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch),
            to: to,
            isPrivate: isPrivate,
          );

          if (isPrivate) {
            final me = _currentUser;
            if (me != null) {
              String? other;
              if (to == me) {
                other = msg.username;
              } else if (msg.username == me && to != null) {
                other = to;
              }
              if (other != null) {
                final list = _privateConversations.putIfAbsent(other, () => []);
                list.add(msg);
                final ctrl = _pmStreams[other];
                ctrl?.add(msg);
                final viewing = (_activePrivateWith == other && _tabIndex == 0);
                final isIncomingForMe = (msg.username != me && to == me);
                if (!viewing && isIncomingForMe) {
                  _unreadCounts[other] = (_unreadCounts[other] ?? 0) + 1;
                  setState(() {});
                }
                if (_activePrivateWith == other) {
                  // Update main chat if viewing this conversation
                  setState(() {});
                  WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
                }
              }
            }
            // Do not show private message in public timeline
          } else {
            setState(() => _messages.add(msg));
            WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
          }

          if (!isPrivate && msg.username == 'SYSTEM' && _tabIndex == 1) {
            _loadUsers();
          }
        } catch (_) {
          // ignore malformed
        }
      }, onDone: () {
        setState(() {
          _channel = null;
          _currentUser = null;
          _users = [];
          _activePrivateWith = null;
          _privateConversations.clear();
          _pmStreams.forEach((_, c) => c.close());
          _pmStreams.clear();
          _unreadCounts.clear();
        });
      }, onError: (_) {
        setState(() {
          _channel = null;
          _currentUser = null;
          _users = [];
          _activePrivateWith = null;
          _privateConversations.clear();
          _pmStreams.forEach((_, c) => c.close());
          _pmStreams.clear();
          _unreadCounts.clear();
        });
      });
    } catch (e) {
      if (mounted) {
        setState(() => _connecting = false);
        _showSnack('Failed to connect: $e');
      }
    }
  }

  void _disconnect() {
    _channel?.sink.close();
    setState(() {
      _channel = null;
      _currentUser = null;
      _users = [];
      _activePrivateWith = null;
      _privateConversations.clear();
      _pmStreams.forEach((_, c) => c.close());
      _pmStreams.clear();
      _unreadCounts.clear();
    });
  }

  void _sendMessage() {
    if (_channel == null) return;
    final content = _messageController.text.trim();
    if (content.isEmpty) return;
    final to = _activePrivateWith;
    if (to == null){
      _showSnack('Please select a user');
      return;
    }
    _sendPrivate(to, content);
    _messageController.clear();
    _scrollToBottom();
  }

  void _sendPrivate(String to, String content) {
    final ch = _channel;
    if (ch == null) return;
    final payload = jsonEncode({'content': content, 'to': to});
    ch.sink.add(payload);
  }

  Future<void> _loadPrivateHistory(String user) async {
    final me = _currentUser;
    final base = _baseHttp;
    if (me == null || base == null) return;
    try {
      final uri = Uri.parse('$base/api/private/history?user=${Uri.encodeQueryComponent(me)}&peer=${Uri.encodeQueryComponent(user)}&limit=200');
      final resp = await http.get(uri);
      if (resp.statusCode == 200) {
        final arr = jsonDecode(resp.body);
        if (arr is List) {
          final history = arr.map<_ChatMessage>((e) {
            final m = e as Map<String, dynamic>;
            return _ChatMessage(
              username: (m['username'] as String?) ?? 'Unknown',
              content: (m['content'] as String?) ?? '',
              timestamp: DateTime.fromMillisecondsSinceEpoch(((m['timestamp'] as num?)?.toInt()) ?? DateTime.now().millisecondsSinceEpoch),
              to: m['to'] as String?,
              isPrivate: (m['private'] == true),
            );
          }).toList()
            ..sort((a, b) => a.timestamp.millisecondsSinceEpoch.compareTo(b.timestamp.millisecondsSinceEpoch));
          _privateConversations[user] = history;
          _pmStreams.putIfAbsent(user, () => StreamController<_ChatMessage>.broadcast());
          setState(() {});
        }
      }
    } catch (_) {
      // ignore
    }
  }

  void _openPrivateChat(String user) async {
    final me = _currentUser;
    if (me == null) {
      _showSnack('Connect first');
      return;
    }
    // Ensure conversation structure exists
    _privateConversations.putIfAbsent(user, () => []);
    _pmStreams.putIfAbsent(user, () => StreamController<_ChatMessage>.broadcast());

    // Load previous history from backend
    await _loadPrivateHistory(user);

    setState(() {
      _activePrivateWith = user;
      _unreadCounts[user] = 0; // mark as read when opening
      _tabIndex = 0; // switch to Chat tab
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _loadUsers() async {
    final base = _baseHttp;
    if (base == null) return;
    try {
      final resp = await http.get(Uri.parse('$base/api/users'));
      if (resp.statusCode == 200) {
        final arr = jsonDecode(resp.body);
        if (arr is List) {
          final list = arr.map((e) => e.toString()).where((u) => u != _currentUser).toList();
          setState(() => _users = list);
        }
      }
    } catch (_) {
      // ignore
    }
  }

  void _scrollToBottom() {
    if (!_listController.hasClients) return;
    _listController.animateTo(
      _listController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _channel != null;
    return Scaffold(backgroundColor: const Color(0xFFE5DDD5),
      appBar: AppBar(
        title: const Text('Chat-Me'),
        actions: [
          if (_tabIndex == 1)
            IconButton(
              onPressed: _loadUsers,
              tooltip: 'Refresh users',
              icon: const Icon(Icons.refresh),
            ),
          if (connected)
            IconButton(
              onPressed: _disconnect,
              tooltip: 'Logout',
              icon: const Icon(Icons.power_settings_new, color: Colors.red,),
            )
          else
            IconButton(
                onPressed: (_connecting || _usernameController.text.trim().isEmpty) ? null : _connect,
                icon: _connecting
                    ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.wifi))
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabIndex,
        onTap: (i) async {
          setState(() => _tabIndex = i);
          if (i == 1) {
            await _loadUsers();
          }
        },
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          BottomNavigationBarItem(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.group_outlined),
                if ((_unreadCounts.values.fold<int>(0, (p, c) => p + c)) > 0)
                  Positioned(
                    right: -6,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      child: Text(
                        _unreadCounts.values.fold<int>(0, (p, c) => p + c).toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
            label: 'Users',
          ),
        ],
      ),
      body: _tabIndex == 0
          ? Column(
        children: [
          Visibility(
            visible: !connected,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _usernameController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          border: OutlineInputBorder(), labelText: 'Username'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                      onPressed: connected || _connecting || _usernameController.text.trim().isEmpty ? null : _connect,
                      child: const Text('Connect'))
                ],
              ),
            ),
          ),
          if (_activePrivateWith != null)
            Container(
              color: Colors.amber.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.lock, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Private with ' + _activePrivateWith!)),
                  TextButton.icon(
                    onPressed: () async {
                      setState(() {
                        _activePrivateWith = null;
                        _tabIndex = 1; // navigate to Users tab
                      });
                      await _loadUsers();
                    },
                    icon: const Icon(Icons.close),
                    label: const Text('Close'),
                  )
                ],
              ),
            ),
          const Divider(height: 0),
          if(_activePrivateWith != null) Expanded(
            child: Builder(builder: (context) {
              final inPrivate = _activePrivateWith != null;
              final data = inPrivate
                  ? (_privateConversations[_activePrivateWith!] ?? const <_ChatMessage>[])
                  : _messages;
              return ListView.builder(
                controller: _listController,
                padding: const EdgeInsets.all(8),
                itemCount: data.length,
                itemBuilder: (context, index) {
                  final m = data[index];
                  final isSystem = !inPrivate && m.username == 'SYSTEM';
                  final isMe = !isSystem && m.username == _currentUser;
                  final time = DateFormat.Hm().format(m.timestamp);

                  if (isSystem) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            m.content,
                            style: const TextStyle(fontSize: 12, color: Colors.black54),
                          ),
                        ),
                      ),
                    );
                  }

                  const outgoingColor = Color(0xFFDCF8C6); // WhatsApp-like green
                  final incomingColor = Colors.white;

                  return Align(
                    alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.75,
                      ),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                        decoration: BoxDecoration(
                          color: isMe ? outgoingColor : incomingColor,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(16),
                            topRight: const Radius.circular(16),
                            bottomLeft: Radius.circular(isMe ? 16 : 4),
                            bottomRight: Radius.circular(isMe ? 4 : 16),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 2,
                              offset: const Offset(0, 1),
                            )
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isMe && !inPrivate)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  m.username,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            Text(m.content),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  time,
                                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                                ),
                              ],
                            )
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            }),
          ),
          if(connected)const Divider(height: 0),
          if(connected && _activePrivateWith != null) SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          )
                        ],
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 4),
                          Expanded(
                            child: TextField(
                              controller: _messageController,
                              enabled: connected,
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => _sendMessage(),
                              minLines: 1,
                              maxLines: 5,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: _activePrivateWith == null ? 'Type a message' : 'Message ${_activePrivateWith}',
                                border: InputBorder.none,
                              ),
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Builder(builder: (context) {
                    final hasText = _messageController.text.trim().isNotEmpty;
                    return CircleAvatar(
                      radius: 20,
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      child: IconButton(
                        icon: Icon(Icons.send , color: Colors.white),
                        onPressed: connected && hasText ? _sendMessage : null,
                        tooltip: 'Send',
                      ),
                    );
                  }),
                ],
              ),
            ),
          )
        ],
      )
          : RefreshIndicator(
        onRefresh: _loadUsers,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (_users.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Center(child: Text((_channel != null) ? 'No users online' : 'Connect to see users')),
              )
            else ..._users.map((u) => ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(u),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline),
                  if ((_unreadCounts[u] ?? 0) > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        (_unreadCounts[u] ?? 0).toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ]
                ],
              ),
              onTap: () => _openPrivateChat(u),
            )),
          ],
        ),
      ),
    );
  }
}

class _ChatMessage {
  final String username;
  final String content;
  final DateTime timestamp;
  final String? to;
  final bool isPrivate;
  _ChatMessage({required this.username, required this.content, required this.timestamp, this.to, this.isPrivate = false});
}
