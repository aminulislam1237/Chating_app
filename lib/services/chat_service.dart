import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/message.dart';
import '../models/contact.dart';

class ChatService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Send Message
  Future<void> sendMessage(String receiverId, String message) async {
    final String currentUserId = _auth.currentUser!.uid;
    final Timestamp timestamp = Timestamp.now();

    Message newMessage = Message(
      senderId: currentUserId,
      receiverId: receiverId,
      message: message,
      timestamp: timestamp,
    );

    List<String> ids = [currentUserId, receiverId];
    ids.sort();
    String chatRoomId = ids.join("_");

    await _firestore
        .collection('chatRooms')
        .doc(chatRoomId)
        .collection('messages')
        .add(newMessage.toMap());

    // Update chat room metadata
    await _firestore.collection('chatRooms').doc(chatRoomId).set({
      'members': ids,
      'lastMessage': message,
      'lastMessageTime': timestamp,
    }, SetOptions(merge: true));
  }

  // Get Messages
  Stream<QuerySnapshot> getMessages(String userId, String otherUserId) {
    List<String> ids = [userId, otherUserId];
    ids.sort();
    String chatRoomId = ids.join("_");

    return _firestore
        .collection('chatRooms')
        .doc(chatRoomId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots();
  }

  String _roomIdWith(String otherUserId) {
    final ids = [_auth.currentUser!.uid, otherUserId]..sort();
    return ids.join('_');
  }

  Future<void> markMessagesAsSeen(String otherUserId) async {
    final roomId = _roomIdWith(otherUserId);
    final query = await _firestore
        .collection('chatRooms')
        .doc(roomId)
        .collection('messages')
        .where('receiverId', isEqualTo: _auth.currentUser!.uid)
        .where('isSeen', isEqualTo: false)
        .get();
    for (final doc in query.docs) {
      await doc.reference.update({'isSeen': true});
    }
  }

  Future<void> setTyping(String otherUserId, bool isTyping) async {
    final roomId = _roomIdWith(otherUserId);
    await _firestore.collection('chatRooms').doc(roomId).set({
      'typing_${_auth.currentUser!.uid}': isTyping,
    }, SetOptions(merge: true));
  }

  Future<void> ensureRoomExists(String otherUserId) async {
    final roomId = _roomIdWith(otherUserId);
    final doc = await _firestore.collection('chatRooms').doc(roomId).get();
    if (!doc.exists) {
      final members = [_auth.currentUser!.uid, otherUserId]..sort();
      await _firestore.collection('chatRooms').doc(roomId).set({
        'members': members,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> createGroup(
      String groupName, List<Contact> selectedContacts) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final memberIds = [user.uid, ...selectedContacts.map((c) => c.uid)];

    final group = {
      'name': groupName,
      'members': memberIds,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': user.uid,
    };

    await _firestore.collection('groups').add(group);
  }

  Future<void> leaveGroup(String groupId) async {
    final uid = _auth.currentUser!.uid;
    await _firestore.collection('groups').doc(groupId).update({
      'members': FieldValue.arrayRemove([uid]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    try {
      await _firestore
          .collection('groups')
          .doc(groupId)
          .collection('reads')
          .doc(uid)
          .delete();
    } catch (_) {}
  }

  Future<void> deleteContact(String contactId) async {
    final myUid = _auth.currentUser!.uid;

    final ids = [myUid, contactId]..sort();
    final chatRoomId = ids.join('_');
    final chatRoomRef = _firestore.collection('chatRooms').doc(chatRoomId);

    // 1) Remove from my contacts immediately (independent write)
    await _firestore
        .collection('contacts')
        .doc(myUid)
        .collection('contacts')
        .doc(contactId)
        .delete();

    // 2) Delete messages in safe chunks (avoid 500-op batch limit)
    while (true) {
      final chunk = await chatRoomRef.collection('messages').limit(400).get();
      if (chunk.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final d in chunk.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }

    // 3) Delete chat room doc
    try {
      await chatRoomRef.delete();
    } catch (_) {}

    // 4) Best-effort reciprocal contact removal (may be denied by rules)
    try {
      await _firestore
          .collection('contacts')
          .doc(contactId)
          .collection('contacts')
          .doc(myUid)
          .delete();
    } catch (_) {}
  }
}
