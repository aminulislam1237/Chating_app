import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../models/contact.dart';
import '../../services/chat_service.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _groupNameController = TextEditingController();
  final List<Contact> _selectedContacts = [];
  List<Contact> _allContacts = [];
  bool _isLoading = true;
  bool _isCreating = false;
  final ChatService _chatService = ChatService();

  @override
  void initState() {
    super.initState();
    _fetchContacts();
  }

  Future<void> _fetchContacts() async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final contactsSnapshot = await FirebaseFirestore.instance
        .collection('contacts')
        .doc(uid)
        .collection('contacts')
        .get();
    final userIds = contactsSnapshot.docs.map((doc) => doc.id).toList();

    if (userIds.isNotEmpty) {
      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .where(FieldPath.documentId, whereIn: userIds)
          .get();
      setState(() {
        _allContacts = usersSnapshot.docs
            .map((doc) => Contact.fromFirestore(doc))
            .toList();
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _toggleContact(Contact contact) {
    setState(() {
      if (_selectedContacts.contains(contact)) {
        _selectedContacts.remove(contact);
      } else {
        _selectedContacts.add(contact);
      }
    });
  }

  Future<void> _createGroup() async {
    if (_groupNameController.text.trim().isEmpty || _selectedContacts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Please enter a group name and select at least one member.')),
      );
      return;
    }

    setState(() => _isCreating = true);
    try {
      await _chatService.createGroup(
          _groupNameController.text.trim(), _selectedContacts);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error creating group: $e')));
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Group'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _groupNameController,
              decoration: InputDecoration(
                labelText: 'Group Name',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const Divider(),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _allContacts.isEmpty
                    ? const Center(
                        child: Text('You have no contacts to add to a group.'))
                    : ListView.builder(
                        itemCount: _allContacts.length,
                        itemBuilder: (context, index) {
                          final contact = _allContacts[index];
                          final isSelected =
                              _selectedContacts.contains(contact);
                          return CheckboxListTile(
                            title: Text(contact.username),
                            subtitle: Text(contact.email),
                            value: isSelected,
                            onChanged: (_) => _toggleContact(contact),
                            secondary: CircleAvatar(
                              backgroundImage: contact.profilePictureUrl != null
                                  ? NetworkImage(contact.profilePictureUrl!)
                                  : null,
                              child: contact.profilePictureUrl == null
                                  ? Text(contact.username.isNotEmpty
                                      ? contact.username[0].toUpperCase()
                                      : '?')
                                  : null,
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isCreating ? null : _createGroup,
        label: _isCreating
            ? const CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation(Colors.white))
            : const Text('Create Group'),
        icon: _isCreating ? null : const Icon(Icons.check),
      ),
    );
  }
}
