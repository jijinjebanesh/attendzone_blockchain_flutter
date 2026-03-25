import 'dart:convert';
import 'dart:io';

import 'package:attendzone_bc/Api/Api.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ProjectChatApi {
  static String get _baseUrl => '${devUrl.replaceAll(RegExp(r'/+$'), '')}/api/project-chat';

  Future<String> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token == null || token.isEmpty) {
      throw Exception('Missing authentication token');
    }
    return token;
  }

  Future<Map<String, String>> _headers({bool json = true}) async {
    final token = await _getToken();
    return {
      'x-auth-token': token,
      if (json) 'Content-Type': 'application/json',
    };
  }

  Future<List<ProjectChatProject>> getProjects() async {
    final response = await http.get(
      Uri.parse('$_baseUrl/projects'),
      headers: await _headers(json: false),
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to fetch chat projects (${response.statusCode})');
    }

    final List<dynamic> payload = jsonDecode(response.body) as List<dynamic>;
    return payload
        .map((item) => ProjectChatProject.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<ProjectChatMessage>> getMessages(String projectId, {int? afterTimestamp}) async {
    final uri = Uri.parse('$_baseUrl/messages/$projectId').replace(
      queryParameters: {
        if (afterTimestamp != null) 'afterTimestamp': '$afterTimestamp',
      },
    );

    final response = await http.get(
      uri,
      headers: await _headers(json: false),
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to fetch messages (${response.statusCode})');
    }

    final List<dynamic> payload = jsonDecode(response.body) as List<dynamic>;
    return payload
        .map((item) => ProjectChatMessage.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<ProjectChatMessage> addMessage({
    required String projectId,
    required String message,
    required String type,
    Map<String, dynamic>? metadata,
    String? caption,
    String? replyTo,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/add'),
      headers: await _headers(),
      body: jsonEncode({
        'projectId': projectId,
        'message': message,
        'type': type,
        if (metadata != null) 'metadata': metadata,
        if (caption != null && caption.isNotEmpty) 'caption': caption,
        if (replyTo != null && replyTo.isNotEmpty) 'replyTo': replyTo,
      }),
    );

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception('Failed to add message (${response.statusCode})');
    }

    return ProjectChatMessage.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> uploadFile({
    required String projectId,
    required String type,
    required File file,
  }) async {
    final token = await _getToken();
    final request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/upload'))
      ..headers['x-auth-token'] = token
      ..fields['projectId'] = projectId
      ..fields['type'] = type
      ..files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      throw Exception('Failed to upload file (${streamed.statusCode})');
    }

    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> react({
    required String messageId,
    required String reaction,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/react'),
      headers: await _headers(),
      body: jsonEncode({
        'messageId': messageId,
        'reaction': reaction,
      }),
    );
    if (response.statusCode != 200) {
      throw Exception('Failed to update reaction (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<ProjectChatMessage> createPoll({
    required String projectId,
    required String question,
    required List<String> options,
    bool isMultiSelect = false,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/poll'),
      headers: await _headers(),
      body: jsonEncode({
        'projectId': projectId,
        'question': question,
        'options': options,
        'isMultiSelect': isMultiSelect,
      }),
    );

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception('Failed to create poll (${response.statusCode})');
    }

    return ProjectChatMessage.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<ProjectChatMessage> voteInPoll({
    required String pollId,
    required List<int> selectedOptions,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/poll/vote'),
      headers: await _headers(),
      body: jsonEncode({
        'pollId': pollId,
        'selectedOptions': selectedOptions,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to vote in poll (${response.statusCode})');
    }

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final poll = payload['poll'] as Map<String, dynamic>?;
    if (poll == null) {
      throw Exception('Invalid poll vote response');
    }
    return ProjectChatMessage.fromJson(poll);
  }

  Future<void> markAsRead(String messageId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/read'),
      headers: await _headers(),
      body: jsonEncode({'messageId': messageId}),
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to mark message as read (${response.statusCode})');
    }
  }

  Future<void> softDeleteMessage(String messageId) async {
    final response = await http.delete(
      Uri.parse('$_baseUrl/message/$messageId'),
      headers: await _headers(json: false),
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to delete message (${response.statusCode})');
    }
  }
}

class ProjectChatProject {
  final String id;
  final String title;
  final String description;
  final String status;
  final String? managerId;
  final List<String> teamMemberIds;

  const ProjectChatProject({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
    required this.managerId,
    required this.teamMemberIds,
  });

  factory ProjectChatProject.fromJson(Map<String, dynamic> json) {
    final rawTeam = json['teamMembers'] as List<dynamic>? ?? const [];
    return ProjectChatProject(
      id: _readId(json['_id'] ?? json['id']),
      title: _readString(json['title'], fallback: 'Untitled Project'),
      description: _readString(json['description']),
      status: _readString(json['status'], fallback: 'Active'),
      managerId: _nullableId(json['managerId']),
      teamMemberIds: rawTeam.map(_readId).where((id) => id.isNotEmpty).toList(),
    );
  }
}

class ProjectChatUser {
  final String id;
  final String name;
  final String email;

  const ProjectChatUser({
    required this.id,
    required this.name,
    required this.email,
  });

  factory ProjectChatUser.fromJson(Map<String, dynamic> json) {
    return ProjectChatUser(
      id: _readId(json['_id'] ?? json['id']),
      name: _readString(json['name'], fallback: 'User'),
      email: _readString(json['email']),
    );
  }
}

class ProjectChatReaction {
  final String senderId;
  final String emoji;
  final DateTime? timestamp;

  const ProjectChatReaction({
    required this.senderId,
    required this.emoji,
    required this.timestamp,
  });

  factory ProjectChatReaction.fromJson(Map<String, dynamic> json) {
    return ProjectChatReaction(
      senderId: _readId(json['sender']),
      emoji: _readString(json['emoji']),
      timestamp: _readDateTime(json['timestamp']),
    );
  }
}

class ProjectChatPollOption {
  final String text;
  final List<String> voterIds;

  const ProjectChatPollOption({
    required this.text,
    required this.voterIds,
  });

  factory ProjectChatPollOption.fromJson(Map<String, dynamic> json) {
    final rawVoters = json['voters'] as List<dynamic>? ?? const [];
    return ProjectChatPollOption(
      text: _readString(json['text']),
      voterIds: rawVoters.map(_readId).where((id) => id.isNotEmpty).toList(),
    );
  }
}

class ProjectChatReplyPreview {
  final String id;
  final String senderId;
  final String message;
  final String type;
  final Map<String, dynamic>? metadata;
  final String? caption;

  const ProjectChatReplyPreview({
    required this.id,
    required this.senderId,
    required this.message,
    required this.type,
    required this.metadata,
    required this.caption,
  });

  factory ProjectChatReplyPreview.fromJson(Map<String, dynamic> json) {
    return ProjectChatReplyPreview(
      id: _readId(json['_id'] ?? json['id']),
      senderId: _readId(json['sender']),
      message: _readString(json['message']),
      type: _readString(json['type'], fallback: 'text'),
      metadata: json['metadata'] is Map<String, dynamic>
          ? json['metadata'] as Map<String, dynamic>
          : null,
      caption: _readNullableString(json['caption']),
    );
  }
}

class ProjectChatMessage {
  final String id;
  final String projectId;
  final String senderId;
  final ProjectChatUser? sender;
  final String message;
  final String type;
  final Map<String, dynamic>? metadata;
  final String? caption;
  final ProjectChatReplyPreview? replyTo;
  final String status;
  final List<String> readByIds;
  final List<ProjectChatReaction> reactions;
  final String? question;
  final List<ProjectChatPollOption> options;
  final bool isMultiSelect;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? tempId;

  const ProjectChatMessage({
    required this.id,
    required this.projectId,
    required this.senderId,
    required this.sender,
    required this.message,
    required this.type,
    required this.metadata,
    required this.caption,
    required this.replyTo,
    required this.status,
    required this.readByIds,
    required this.reactions,
    required this.question,
    required this.options,
    required this.isMultiSelect,
    required this.createdAt,
    required this.updatedAt,
    required this.tempId,
  });

  ProjectChatMessage copyWith({
    String? id,
    String? projectId,
    String? senderId,
    ProjectChatUser? sender,
    bool senderSet = false,
    String? message,
    String? type,
    Map<String, dynamic>? metadata,
    bool metadataSet = false,
    String? caption,
    bool captionSet = false,
    ProjectChatReplyPreview? replyTo,
    bool replyToSet = false,
    String? status,
    List<String>? readByIds,
    List<ProjectChatReaction>? reactions,
    String? question,
    bool questionSet = false,
    List<ProjectChatPollOption>? options,
    bool optionsSet = false,
    bool? isMultiSelect,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? tempId,
    bool tempIdSet = false,
  }) {
    return ProjectChatMessage(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      senderId: senderId ?? this.senderId,
      sender: senderSet ? sender : this.sender,
      message: message ?? this.message,
      type: type ?? this.type,
      metadata: metadataSet ? metadata : this.metadata,
      caption: captionSet ? caption : this.caption,
      replyTo: replyToSet ? replyTo : this.replyTo,
      status: status ?? this.status,
      readByIds: readByIds ?? this.readByIds,
      reactions: reactions ?? this.reactions,
      question: questionSet ? question : this.question,
      options: optionsSet ? (options ?? const []) : this.options,
      isMultiSelect: isMultiSelect ?? this.isMultiSelect,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      tempId: tempIdSet ? tempId : this.tempId,
    );
  }

  factory ProjectChatMessage.fromJson(Map<String, dynamic> json) {
    final rawReadBy = json['readBy'] as List<dynamic>? ?? const [];
    final rawReactions = json['reactions'] as List<dynamic>? ?? const [];
    final rawOptions = json['options'] as List<dynamic>? ?? const [];
    final senderMap = json['sender'] is Map<String, dynamic>
        ? json['sender'] as Map<String, dynamic>
        : null;

    final replyMap = json['replyTo'] is Map<String, dynamic>
        ? json['replyTo'] as Map<String, dynamic>
        : null;

    return ProjectChatMessage(
      id: _readId(json['_id'] ?? json['id']),
      projectId: _readId(json['projectId']),
      senderId: _readId(json['sender']),
      sender: senderMap != null ? ProjectChatUser.fromJson(senderMap) : null,
      message: _readString(json['message']),
      type: _readString(json['type'], fallback: 'text'),
      metadata: json['metadata'] is Map<String, dynamic>
          ? json['metadata'] as Map<String, dynamic>
          : null,
      caption: _readNullableString(json['caption']),
      replyTo: replyMap != null ? ProjectChatReplyPreview.fromJson(replyMap) : null,
      status: _readString(json['status'], fallback: 'active'),
      readByIds: rawReadBy.map(_readId).where((id) => id.isNotEmpty).toList(),
      reactions: rawReactions
          .whereType<Map<String, dynamic>>()
          .map(ProjectChatReaction.fromJson)
          .toList(),
      question: _readNullableString(json['question']),
      options: rawOptions
          .whereType<Map<String, dynamic>>()
          .map(ProjectChatPollOption.fromJson)
          .toList(),
      isMultiSelect: json['isMultiSelect'] == true,
      createdAt: _readDateTime(json['createdAt']),
      updatedAt: _readDateTime(json['updatedAt']),
      tempId: _readNullableString(json['tempId']),
    );
  }
}

String _readString(dynamic value, {String fallback = ''}) {
  if (value is String) return value;
  if (value == null) return fallback;
  return '$value';
}

String? _readNullableString(dynamic value) {
  if (value == null) return null;
  if (value is String) {
    return value.isEmpty ? null : value;
  }
  return '$value';
}

String _readId(dynamic value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is Map<String, dynamic>) {
    final id = value['_id'] ?? value['id'];
    return _readString(id);
  }
  return '$value';
}

String? _nullableId(dynamic value) {
  final id = _readId(value);
  return id.isEmpty ? null : id;
}

DateTime? _readDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is String) {
    return DateTime.tryParse(value);
  }
  return null;
}
