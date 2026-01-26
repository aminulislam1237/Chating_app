import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../services/auth_service.dart';
import '../chat/chat_screen.dart';
import '../chat/group_chat_screen.dart';
import '../profile/profile_screen.dart';
import '../../models/contact.dart';
import 'create_group_screen.dart';
import 'dart:async';
import 'package:intl/intl.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final AuthService _authService = AuthService();
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<QuerySnapshot>? _acceptedSub;

  late final AnimationController _fabAnimationController;
  late final Animation<double> _fabAnimation;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _syncAcceptedOutgoingRequests();
    _searchController.addListener(() => setState(() {}));
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() => setState(() {}));

    _fabAnimationController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _fabAnimation = CurvedAnimation(
      parent: _fabAnimationController,
      curve: Curves.easeInOut,
    );
    _fabAnimationController.forward();
  }

  @override
  void dispose() {
    _acceptedSub?.cancel();
    _fabAnimationController.dispose();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void logout() => _authService.signOut();

  void _syncAcceptedOutgoingRequests() {
    final myUid = _auth.currentUser!.uid;
    _acceptedSub = FirebaseFirestore.instance
        .collectionGroup('requests')
        .where('fromUid', isEqualTo: myUid)
        .where('status', isEqualTo: 'accepted')
        .snapshots()
        .listen((snap) async {
      for (final doc in snap.docs) {
        final recipientUid = doc.reference.parent.parent!.id;
        final myContactsRef = FirebaseFirestore.instance
            .collection('contacts')
            .doc(myUid)
            .collection('contacts')
            .doc(recipientUid);
        await myContactsRef.set(
            {'addedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
        await doc.reference.delete();
      }
    });
  }

  void _showAddContactDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Add Contact'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'Enter user email',
            prefixIcon: const Icon(Icons.email_outlined),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8))),
            onPressed: () {
              _addContactByEmail(controller.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _addContactByEmail(String email) async {
    if (email.isEmpty || !mounted) return;
    final currentUid = _auth.currentUser!.uid;
    final users = await FirebaseFirestore.instance
        .collection('users')
        .where('email', isEqualTo: email)
        .limit(1)
        .get();

    if (!mounted) return;
    if (users.docs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('User not found')));
      return;
    }
    final target = users.docs.first;
    if (target.id == currentUid) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You cannot add yourself.')));
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('contacts')
          .doc(target.id)
          .collection('requests')
          .doc(currentUid)
          .set({
        'fromUid': currentUid,
        'addedAt': FieldValue.serverTimestamp(),
        'status': 'pending',
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Friend request sent!')));
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error sending request: $e')));
    }
  }

  Future<void> _acceptRequest(String fromUid) async {
    final myUid = _auth.currentUser!.uid;
    final ts = FieldValue.serverTimestamp();

    try {
      await FirebaseFirestore.instance
          .collection('contacts')
          .doc(myUid)
          .collection('requests')
          .doc(fromUid)
          .update({'status': 'accepted', 'acceptedAt': ts});

      await FirebaseFirestore.instance
          .collection('contacts')
          .doc(myUid)
          .collection('contacts')
          .doc(fromUid)
          .set({'addedAt': ts}, SetOptions(merge: true));

      final ids = [myUid, fromUid]..sort();
      final roomId = ids.join('_');
      await FirebaseFirestore.instance
          .collection('chatRooms')
          .doc(roomId)
          .set({'members': ids, 'createdAt': ts}, SetOptions(merge: true));

      try {
        await FirebaseFirestore.instance
            .collection('contacts')
            .doc(fromUid)
            .collection('contacts')
            .doc(myUid)
            .set({'addedAt': ts}, SetOptions(merge: true));
      } catch (_) {}

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Request accepted.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to accept request: $e')));
      }
    }
  }

  Future<void> _declineRequest(String fromUid) async {
    await FirebaseFirestore.instance
        .collection('contacts')
        .doc(_auth.currentUser!.uid)
        .collection('requests')
        .doc(fromUid)
        .delete();
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Request declined.')));
  }

  Widget _buildAnimatedListItem({required Widget child, required int index}) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 400 + (index * 50)),
      curve: Curves.easeOutCubic,
      builder: (context, value, staticChild) => Opacity(
          opacity: value,
          child: Transform.translate(
              offset: Offset(0, (1 - value) * 20), child: staticChild)),
      child: child,
    );
  }

  Widget _buildEmptyState(
      BuildContext context, IconData icon, String title, String message) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 80, color: theme.colorScheme.secondary.withOpacity(0.7)),
            const SizedBox(height: 24),
            Text(title,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildContactItem(Contact contact, ThemeData theme) {
    return Dismissible(
      key: ValueKey('dm_${contact.uid}'),
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        color: Colors.orange.withOpacity(0.2),
        child: const Icon(Icons.notifications_off, color: Colors.orange),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: Colors.green.withOpacity(0.2),
        child: const Icon(Icons.notifications_active, color: Colors.green),
      ),
      confirmDismiss: (direction) async {
        final mute = direction == DismissDirection.startToEnd;
        await _toggleMuteChat(contact.uid, mute);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(mute
                  ? 'Muted ${contact.username}'
                  : 'Unmuted ${contact.username}')),
        );
        return false;
      },
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          leading: Stack(
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: theme.colorScheme.primaryContainer,
                backgroundImage: contact.profilePictureUrl != null
                    ? NetworkImage(contact.profilePictureUrl!)
                    : null,
                child: (contact.profilePictureUrl == null)
                    ? Text(
                        contact.username.isNotEmpty
                            ? contact.username[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer))
                    : null,
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                      color: contact.isOnline
                          ? Colors.green.shade400
                          : Colors.grey.shade400,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: theme.scaffoldBackgroundColor, width: 2)),
                ),
              )
            ],
          ),
          title: StreamBuilder<DocumentSnapshot>(
            stream: (() {
              final ids = [_auth.currentUser!.uid, contact.uid]..sort();
              final roomId = ids.join('_');
              return FirebaseFirestore.instance
                  .collection('chatRooms')
                  .doc(roomId)
                  .snapshots();
            })(),
            builder: (context, snap) {
              final muted = ((snap.data?.data() as Map<String, dynamic>?)?[
                      'muted_${_auth.currentUser!.uid}'] ==
                  true);
              return Row(
                children: [
                  Expanded(
                      child: Text(contact.username,
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                  if (muted)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.notifications_off,
                          size: 16, color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              );
            },
          ),
          subtitle: StreamBuilder<DocumentSnapshot>(
            stream: (() {
              final ids = [_auth.currentUser!.uid, contact.uid]..sort();
              final roomId = ids.join('_');
              return FirebaseFirestore.instance
                  .collection('chatRooms')
                  .doc(roomId)
                  .snapshots();
            })(),
            builder: (context, snap) {
              final data = snap.data?.data() as Map<String, dynamic>?;
              final preview =
                  (data?['lastMessage'] as String?) ?? contact.email;
              final ts = data?['lastMessageTime'] as Timestamp?;
              final timeText =
                  ts != null ? DateFormat.jm().format(ts.toDate()) : '';
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            theme.textTheme.bodySmall?.color?.withOpacity(0.8),
                      ),
                    ),
                  ),
                  if (timeText.isNotEmpty)
                    Text(
                      timeText,
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                ],
              );
            },
          ),
          trailing: StreamBuilder<QuerySnapshot>(
            stream: (() {
              final ids = [_auth.currentUser!.uid, contact.uid]..sort();
              final roomId = ids.join('_');
              return FirebaseFirestore.instance
                  .collection('chatRooms')
                  .doc(roomId)
                  .collection('messages')
                  .where('receiverId', isEqualTo: _auth.currentUser!.uid)
                  .where('isSeen', isEqualTo: false)
                  .snapshots();
            })(),
            builder: (context, snapshot) {
              final unread = snapshot.data?.size ?? 0;
              if (unread > 0) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(12)),
                  child: Text('$unread',
                      style: TextStyle(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.bold)),
                );
              }
              return Icon(Icons.chevron_right,
                  color: theme.colorScheme.outline.withOpacity(0.5));
            },
          ),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => ChatScreen(
                      receiverUserEmail: contact.email,
                      receiverUserID: contact.uid))),
        ),
      ),
    );
  }

  Widget _buildGroupItem(DocumentSnapshot group, ThemeData theme) {
    final groupData = group.data() as Map<String, dynamic>;
    return Dismissible(
      key: ValueKey('grp_${group.id}'),
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        color: Colors.orange.withOpacity(0.2),
        child: const Icon(Icons.notifications_off, color: Colors.orange),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: Colors.green.withOpacity(0.2),
        child: const Icon(Icons.notifications_active, color: Colors.green),
      ),
      confirmDismiss: (direction) async {
        final mute = direction == DismissDirection.startToEnd;
        await _toggleMuteGroup(group.id, mute);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(mute ? 'Muted group' : 'Unmuted group')),
        );
        return false;
      },
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          leading: CircleAvatar(
              radius: 25,
              backgroundColor: theme.colorScheme.secondaryContainer,
              child: Text(groupData['name'][0].toUpperCase(),
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSecondaryContainer))),
          title: StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance
                .collection('groups')
                .doc(group.id)
                .snapshots(),
            builder: (context, snap) {
              final muted = ((snap.data?.data() as Map<String, dynamic>?)?[
                      'muted_${_auth.currentUser!.uid}'] ==
                  true);
              return Row(
                children: [
                  Expanded(
                      child: Text(groupData['name'],
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                  if (muted)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.notifications_off,
                          size: 16, color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              );
            },
          ),
          subtitle: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('groups')
                .doc(group.id)
                .collection('messages')
                .orderBy('timestamp', descending: true)
                .limit(1)
                .snapshots(),
            builder: (context, lastSnap) {
              String members = "${groupData['members'].length} members";
              String preview = '';
              String timeText = '';
              if (lastSnap.hasData && lastSnap.data!.docs.isNotEmpty) {
                final d =
                    lastSnap.data!.docs.first.data() as Map<String, dynamic>;
                preview =
                    "${(d['senderName'] as String? ?? 'Member')}: ${(d['text'] as String? ?? '')}";
                final ts = d['timestamp'] as Timestamp?;
                if (ts != null) {
                  timeText = DateFormat.jm().format(ts.toDate());
                }
              }
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      preview.isEmpty ? members : '$members · $preview',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            theme.textTheme.bodySmall?.color?.withOpacity(0.8),
                      ),
                    ),
                  ),
                  if (timeText.isNotEmpty)
                    Text(
                      timeText,
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                ],
              );
            },
          ),
          trailing: StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance
                .collection('groups')
                .doc(group.id)
                .collection('reads')
                .doc(_auth.currentUser!.uid)
                .snapshots(),
            builder: (context, readSnap) {
              final lastRead = (readSnap.data?.data()
                      as Map<String, dynamic>?)?['lastReadAt'] as Timestamp? ??
                  Timestamp.fromMillisecondsSinceEpoch(0);
              return StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('groups')
                    .doc(group.id)
                    .collection('messages')
                    .where('timestamp', isGreaterThan: lastRead)
                    .snapshots(),
                builder: (context, msgSnap) {
                  final unread = msgSnap.data?.size ?? 0;
                  if (unread > 0) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${unread > 99 ? '99+' : unread}',
                        style: TextStyle(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  }
                  return Icon(Icons.chevron_right,
                      color: theme.colorScheme.outline.withOpacity(0.5));
                },
              );
            },
          ),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => GroupChatScreen(
                      groupId: group.id, groupName: groupData['name']))),
        ),
      ),
    );
  }

  Widget _buildRequestItem(DocumentSnapshot document) {
    final fromUid = document.id;
    final theme = Theme.of(context);
    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('users').doc(fromUid).get(),
      builder: (context, snapshot) {
        if (!snapshot.hasData)
          return const ListTile(title: Text('Loading request...'));
        final contact = Contact.fromFirestore(snapshot.data!);

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundImage: contact.profilePictureUrl != null
                          ? NetworkImage(contact.profilePictureUrl!)
                          : null,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: (contact.profilePictureUrl == null)
                          ? Text(
                              contact.username.isNotEmpty
                                  ? contact.username[0].toUpperCase()
                                  : '?',
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onPrimaryContainer))
                          : null,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(contact.username,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 4),
                            Text(contact.email,
                                style: theme.textTheme.bodySmall!)
                          ]),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(
                      onPressed: () => _declineRequest(fromUid),
                      child: const Text('Decline')),
                  const SizedBox(width: 8),
                  ElevatedButton(
                      onPressed: () => _acceptRequest(fromUid),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8))),
                      child: const Text('Accept'))
                ]),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: NestedScrollView(
          headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
            return <Widget>[
              SliverAppBar(
                pinned: false,
                floating: true,
                snap: true,
                leading: Padding(
                  padding: const EdgeInsets.only(left: 8.0),
                  child: GestureDetector(
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ProfileScreen())),
                    child: StreamBuilder<DocumentSnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('users')
                          .doc(_auth.currentUser!.uid)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting)
                          return const CircleAvatar(radius: 20);
                        if (!snapshot.hasData || snapshot.data?.data() == null)
                          return const CircleAvatar(
                              radius: 20, child: Icon(Icons.person));
                        final userData =
                            snapshot.data!.data() as Map<String, dynamic>;
                        final profilePicUrl =
                            userData['profilePictureUrl'] as String?;
                        final username = userData['username'] ?? '';

                        return Tooltip(
                          message: 'Profile Settings',
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            backgroundImage: profilePicUrl != null
                                ? NetworkImage(profilePicUrl)
                                : null,
                            child: (profilePicUrl == null)
                                ? Text(
                                    username.isNotEmpty
                                        ? username[0].toUpperCase()
                                        : '?',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: theme
                                            .colorScheme.onPrimaryContainer))
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                title: Text("Chats",
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold)),
                bottom: TabBar(
                  controller: _tabController,
                  indicatorColor: theme.colorScheme.primary,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelColor: theme.colorScheme.primary,
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                  unselectedLabelColor:
                      theme.colorScheme.onSurface.withOpacity(0.7),
                  tabs: const [
                    Tab(text: 'Messages'),
                    Tab(text: 'Groups'),
                    Tab(text: 'Requests')
                  ],
                ),
              ),
            ];
          },
          body: TabBarView(
            controller: _tabController,
            children: [
              // Contacts Tab
              Column(children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                          hintText: 'Search by username or email...',
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor:
                              theme.colorScheme.surfaceVariant.withOpacity(0.5),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none))),
                ),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('contacts')
                        .doc(_auth.currentUser!.uid)
                        .collection('contacts')
                        .snapshots(),
                    builder: (context, contactSnapshot) {
                      if (contactSnapshot.hasError)
                        return _buildEmptyState(context, Icons.error_outline,
                            'Error', 'Failed to load your contacts.');
                      if (contactSnapshot.connectionState ==
                          ConnectionState.waiting)
                        return const Center(child: CircularProgressIndicator());
                      if (contactSnapshot.data!.docs.isEmpty)
                        return _buildEmptyState(
                            context,
                            Icons.chat_bubble_outline_rounded,
                            'No Conversations',
                            'You have no messages yet. Start a conversation by adding a contact.');

                      return FutureBuilder<List<Contact>>(
                        future:
                            _fetchContactDetails(contactSnapshot.data!.docs),
                        builder: (context, detailSnapshot) {
                          if (detailSnapshot.connectionState ==
                              ConnectionState.waiting)
                            return const Center(
                                child: CircularProgressIndicator());
                          if (!detailSnapshot.hasData)
                            return _buildEmptyState(
                                context,
                                Icons.error_outline,
                                'Error',
                                'Could not load contact details.');

                          final allContacts = detailSnapshot.data!;
                          final filteredContacts = allContacts
                              .where((c) =>
                                  c.username.toLowerCase().contains(
                                      _searchController.text.toLowerCase()) ||
                                  c.email.toLowerCase().contains(
                                      _searchController.text.toLowerCase()))
                              .toList();

                          if (filteredContacts.isEmpty &&
                              _searchController.text.isNotEmpty)
                            return _buildEmptyState(
                                context,
                                Icons.search_off,
                                'No Results Found',
                                'No contacts match your search.');
                          if (filteredContacts.isEmpty)
                            return _buildEmptyState(
                                context,
                                Icons.chat_bubble_outline_rounded,
                                'No Conversations',
                                'You have no messages yet. Start a conversation by adding a contact.');

                          return ListView.builder(
                              padding: const EdgeInsets.only(top: 8),
                              itemCount: filteredContacts.length,
                              itemBuilder: (context, index) =>
                                  _buildAnimatedListItem(
                                      index: index,
                                      child: _buildContactItem(
                                          filteredContacts[index], theme)));
                        },
                      );
                    },
                  ),
                ),
              ]),
              // Groups Tab
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('groups')
                    .where('members', arrayContains: _auth.currentUser!.uid)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return _buildEmptyState(context, Icons.error_outline,
                        'Error', 'Failed to load groups.');
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.data!.docs.isEmpty)
                    return _buildEmptyState(
                        context,
                        Icons.group_add_outlined,
                        'No Groups',
                        'You have not joined any groups yet. Create one using the button below!');
                  return ListView.builder(
                      padding: const EdgeInsets.only(top: 8),
                      itemCount: snapshot.data!.docs.length,
                      itemBuilder: (context, index) => _buildAnimatedListItem(
                          index: index,
                          child: _buildGroupItem(
                              snapshot.data!.docs[index], theme)));
                },
              ),
              // Requests Tab
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('contacts')
                    .doc(_auth.currentUser!.uid)
                    .collection('requests')
                    .where('status', isEqualTo: 'pending')
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return _buildEmptyState(context, Icons.error_outline,
                        'Error', 'Failed to load friend requests.');
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.data!.docs.isEmpty)
                    return _buildEmptyState(
                        context,
                        Icons.person_add_disabled_outlined,
                        'No New Requests',
                        'You have no pending friend requests right now.');
                  return ListView.builder(
                      padding: const EdgeInsets.only(top: 16),
                      itemCount: snapshot.data!.docs.length,
                      itemBuilder: (context, index) => _buildAnimatedListItem(
                          index: index,
                          child:
                              _buildRequestItem(snapshot.data!.docs[index])));
                },
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: ScaleTransition(
        scale: _fabAnimation,
        child: FloatingActionButton(
          onPressed: () {
            if (_tabController.index == 1) {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const CreateGroupScreen()));
            } else {
              _showAddContactDialog();
            }
          },
          tooltip: _tabController.index == 1 ? 'Create Group' : 'Add Contact',
          child: Icon(_tabController.index == 1
              ? Icons.group_add
              : Icons.person_add_alt_1),
        ),
      ),
    );
  }

  Future<List<Contact>> _fetchContactDetails(
      List<QueryDocumentSnapshot> contactDocs) async {
    final userIds = contactDocs.map((doc) => doc.id).toList();
    if (userIds.isEmpty) return [];
    final userSnapshots = await FirebaseFirestore.instance
        .collection('users')
        .where(FieldPath.documentId, whereIn: userIds)
        .get();
    return userSnapshots.docs.map((doc) => Contact.fromFirestore(doc)).toList();
  }

  Future<void> _toggleMuteChat(String otherUid, bool mute) async {
    final ids = [_auth.currentUser!.uid, otherUid]..sort();
    final roomId = ids.join('_');
    await FirebaseFirestore.instance.collection('chatRooms').doc(roomId).set(
        {'muted_${_auth.currentUser!.uid}': mute}, SetOptions(merge: true));
  }

  Future<void> _toggleMuteGroup(String groupId, bool mute) async {
    await FirebaseFirestore.instance.collection('groups').doc(groupId).set(
        {'muted_${_auth.currentUser!.uid}': mute}, SetOptions(merge: true));
  }
}
