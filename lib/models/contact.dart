import 'package:cloud_firestore/cloud_firestore.dart';

class Contact {
  final String uid;
  final String username;
  final String email;
  final String? profilePictureUrl;
  final bool isOnline;
  final Timestamp? lastSeen;

  Contact({
    required this.uid,
    required this.username,
    required this.email,
    this.profilePictureUrl,
    required this.isOnline,
    this.lastSeen,
  });

  factory Contact.fromFirestore(DocumentSnapshot userDoc) {
    final data = userDoc.data() as Map<String, dynamic>? ?? {};
    return Contact(
      uid: userDoc.id,
      username: data['username'] ?? '',
      email: data['email'] ?? '',
      profilePictureUrl: data['profilePictureUrl'] as String?,
      isOnline: data['isOnline'] ?? false,
      lastSeen: data['lastSeen'] as Timestamp?,
    );
  }
}
