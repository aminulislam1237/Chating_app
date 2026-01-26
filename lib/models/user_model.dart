import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  final String uid;
  final String email;
  final String username;
  final Timestamp? lastSeen;
  final bool isOnline;

  UserModel({
    required this.uid,
    required this.email,
    required this.username,
    this.lastSeen,
    this.isOnline = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'username': username,
      'lastSeen': lastSeen,
      'isOnline': isOnline,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      uid: map['uid'] ?? '',
      email: map['email'] ?? '',
      username: map['username'] ?? '',
      lastSeen: map['lastSeen'],
      isOnline: map['isOnline'] ?? false,
    );
  }
}