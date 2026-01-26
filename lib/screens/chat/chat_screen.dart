import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../../services/chat_service.dart';
import 'dart:async';

class ChatScreen extends StatefulWidget {
  final String receiverUserEmail;
  final String receiverUserID;

  const ChatScreen({
    super.key,
    required this.receiverUserEmail,
    required this.receiverUserID,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ChatService _chatService = ChatService();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  late final String _roomId;
  late Future<void> _initFuture;

  @override
  void initState() {
    super.initState();
    final ids = [_auth.currentUser!.uid, widget.receiverUserID]..sort();
    _roomId = ids.join('_');
    _initFuture = _initChat();

    _messageController.addListener(() {
      final isTyping = _messageController.text.trim().isNotEmpty;
      _chatService.setTyping(widget.receiverUserID, isTyping);
    });
  }

  Future<void> _initChat() async {
    await _chatService.ensureRoomExists(widget.receiverUserID);
    await _chatService.markMessagesAsSeen(widget.receiverUserID);
    _chatService.setTyping(widget.receiverUserID, false);
  }

  void sendMessage() async {
    if (_messageController.text.trim().isEmpty) return;
    final messageText = _messageController.text;
    _messageController.clear();

    await _chatService.sendMessage(
      widget.receiverUserID,
      messageText,
    );
  }

  String _formatLastSeen(Timestamp? timestamp) {
    if (timestamp == null) return '';
    final lastSeen = timestamp.toDate();
    final now = DateTime.now();
    final difference = now.difference(lastSeen);

    if (difference.inSeconds < 60) {
      return 'Active just now';
    } else if (difference.inMinutes < 60) {
      return 'Active ${difference.inMinutes}m ago';
    } else if (difference.inHours < 24 && now.day == lastSeen.day) {
      return 'Active ${difference.inHours}h ago';
    } else if (difference.inDays == 1 ||
        (difference.inHours < 24 && now.day != lastSeen.day)) {
      return 'Active yesterday';
    } else {
      return 'Active on ${DateFormat.yMd().format(lastSeen)}';
    }
  }

  void _showDeleteContactDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Contact'),
        content: Text(
            'Are you sure you want to delete ${widget.receiverUserEmail}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              try {
                await _chatService.deleteContact(widget.receiverUserID);
              } finally {
                Navigator.pop(ctx);
                Navigator.pop(context); // Go back to home screen
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _chatService.setTyping(widget.receiverUserID, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 1,
        title: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(widget.receiverUserID)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return Text(widget.receiverUserEmail,
                  style: const TextStyle(fontSize: 18));
            }
            final user = snapshot.data!.data() as Map<String, dynamic>? ?? {};
            final username =
                user['username'] as String? ?? widget.receiverUserEmail;
            final isOnline = user['isOnline'] == true;
            final lastSeen = user['lastSeen'] as Timestamp?;

            return Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text(
                    username.isNotEmpty ? username[0].toUpperCase() : '?',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onPrimaryContainer),
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(username,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    if (isOnline)
                      const Text('Online',
                          style: TextStyle(fontSize: 12, color: Colors.green))
                    else
                      Text(_formatLastSeen(lastSeen),
                          style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ],
            );
          },
        ),
        actions: [
          IconButton(
            onPressed: () {
              //Navigator.push(
              // context,
              // MaterialPageRoute(
              //builder: (_) => CallScreen(
              //otherUid: widget.receiverUserID, isCaller: true)));
            },
            icon: const Icon(Icons.call),
            tooltip: 'Audio Call',
          ),
          PopupMenuButton(
            itemBuilder: (context) => [
              PopupMenuItem(
                onTap: _showDeleteContactDialog,
                child: const Text('Delete Contact'),
              ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance
                .collection('chatRooms')
                .doc(_roomId)
                .snapshots(),
            builder: (context, snap) {
              final isTyping = (snap.data?.data() as Map<String, dynamic>?)?[
                      'typing_${widget.receiverUserID}'] ==
                  true;
              return AnimatedOpacity(
                opacity: isTyping ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('Typing...',
                      style:
                          TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                ),
              );
            },
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: FutureBuilder(
                future: _initFuture,
                builder: (context, initSnap) {
                  if (initSnap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return StreamBuilder<QuerySnapshot>(
                    stream: _chatService.getMessages(
                        widget.receiverUserID, _auth.currentUser!.uid),
                    builder: (context, snapshot) {
                      if (snapshot.hasError)
                        return Center(child: Text('Error: ${snapshot.error}'));
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final docs = snapshot.data!.docs;
                      return ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                            vertical: 16, horizontal: 8),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          return _buildMessageItem(docs[index], index);
                        },
                      );
                    },
                  );
                },
              ),
            ),
            _buildMessageInput(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageItem(DocumentSnapshot document, int index) {
    final data = document.data() as Map<String, dynamic>;
    final isMe = data['senderId'] == _auth.currentUser!.uid;
    final time = (data['timestamp'] as Timestamp).toDate();
    final timeText = DateFormat.jm().format(time);

    final messageBubble = Material(
      elevation: 1.0,
      color: isMe
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceVariant,
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(18),
        topRight: const Radius.circular(18),
        bottomLeft: Radius.circular(isMe ? 18 : 4),
        bottomRight: Radius.circular(isMe ? 4 : 18),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              data['message'],
              style: TextStyle(
                fontSize: 15,
                color: isMe
                    ? Theme.of(context).colorScheme.onPrimaryContainer
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeText,
                  style: TextStyle(
                    fontSize: 11,
                    color: (isMe
                            ? Theme.of(context).colorScheme.onPrimaryContainer
                            : Theme.of(context).colorScheme.onSurfaceVariant)
                        .withOpacity(0.7),
                  ),
                ),
                if (isMe)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(
                      (data['isSeen'] == true) ? Icons.done_all : Icons.check,
                      size: 14,
                      color: (data['isSeen'] == true)
                          ? Colors.blue
                          : Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant
                              .withOpacity(0.7),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    // Animate the message bubble into view
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 10),
            child: child,
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        child: Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.75),
            child: messageBubble,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageInput(ThemeData theme) {
    return Material(
      elevation: 5,
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: EdgeInsets.only(
            left: 16,
            right: 8,
            top: 8,
            bottom: MediaQuery.of(context).padding.bottom + 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                maxLines: null, // Allow multiline input
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  filled: true,
                  fillColor: theme.colorScheme.surfaceVariant.withOpacity(0.5),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: sendMessage,
              icon: Icon(Icons.send_rounded, color: theme.colorScheme.primary),
              tooltip: 'Send Message',
            ),
          ],
        ),
      ),
    );
  }
}
