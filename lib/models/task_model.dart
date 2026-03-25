class Task_model {
  final String taskName;
  final String statusName;
  final String email;
  final String? priority;
  final String Description;
  final String task_id;
  final String? projectId;
  final DateTime? createdAt;
  final String? blockchainHash;

  Task_model({
    required this.taskName,
    required this.statusName,
    required this.email,
    required this.Description,
    required this.priority,
    required this.task_id,
    this.projectId,
    this.createdAt,
    this.blockchainHash,
  });

  // Normalize status to match dropdown values
  static String _normalizeStatus(String status) {
    if (status.isEmpty) return 'Not Started';

    // Normalize whitespace and trim
    String normalized = status.trim().replaceAll(RegExp(r'\s+'), ' ');

    // First check if it's already a valid status (case-sensitive match)
    const List<String> validStatuses = [
      'Not Started',
      'In Progress',
      'Completed',
    ];
    if (validStatuses.contains(normalized)) {
      return normalized;
    }

    // Convert to lowercase for comparison
    String lower = normalized.toLowerCase();

    // Remove hyphens and underscores for more flexible matching
    String flexible = lower.replaceAll(RegExp(r'[-_]'), ' ');
    String compact = flexible.replaceAll(RegExp(r'\s+'), '');

    // Map various status values to standard values
    if (flexible.contains('complet') ||
        flexible.contains('done') ||
        flexible.contains('finish')) {
      return 'Completed';
    } else if (flexible.contains('progress') ||
        flexible.contains('ongoing') ||
        flexible.contains('doing')) {
      return 'In Progress';
    } else if (flexible.contains('not') && flexible.contains('start') ||
        flexible.contains('pending') ||
        flexible.contains('todo') ||
        compact == 'todo' ||
        flexible.contains('open')) {
      return 'Not Started';
    }

    // Default to 'Not Started' if no match
    return 'Not Started';
  }

  static String _extractString(dynamic value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return '';
  }

  static String _extractObjectId(dynamic value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is Map<String, dynamic>) {
      final oid = value[r'$oid'];
      if (oid is String) return oid;
      final id = value['id'];
      if (id is String) return id;
      final underscoreId = value['_id'];
      if (underscoreId is String) return underscoreId;
    }
    return '';
  }

  static DateTime? _extractDateTime(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    if (value is Map<String, dynamic>) {
      final date = value[r'$date'];
      if (date is String) return DateTime.tryParse(date);
    }
    return null;
  }

  factory Task_model.fromJson(Map<String, dynamic> json) {
    final rawId = json['_id'] ?? json['task_id'] ?? json['id'];
    final rawProjectId = json['projectId'] ?? json['project_id'];
    final rawAssignedTo = json['assignedTo'] ?? json['assignee'] ?? json['email'];

    final taskName = _extractString(json['taskName']).isNotEmpty
        ? _extractString(json['taskName'])
        : _extractString(json['title']);

    final description = _extractString(json['Description']).isNotEmpty
        ? _extractString(json['Description'])
        : _extractString(json['description']);

    final status = _extractString(json['statusName']).isNotEmpty
        ? _extractString(json['statusName'])
        : _extractString(json['status']);

    final email = _extractString(rawAssignedTo).isNotEmpty
        ? _extractString(rawAssignedTo)
        : _extractObjectId(rawAssignedTo);

    return Task_model(
      taskName: taskName.isNotEmpty ? taskName : 'Untitled Task',
      statusName: _normalizeStatus(status),
      email: email,
      priority: _extractString(json['priority']).isNotEmpty
          ? _extractString(json['priority'])
          : 'Low',
      Description: description.isNotEmpty ? description : 'No description',
      task_id: _extractObjectId(rawId),
      projectId: _extractObjectId(rawProjectId),
      createdAt: _extractDateTime(json['createdAt']),
      blockchainHash: _extractString(json['blockchainHash']).isNotEmpty
          ? _extractString(json['blockchainHash'])
          : null,
    );
  }

  // factory Task_model.fromJson(Map<String, dynamic> json) {
  //   String extractTaskName() {
  //     var title = json['properties']['Task name']['title'];
  //     if (title != null && title.isNotEmpty) {
  //       return title[0]['plain_text'] ?? '';
  //     }
  //     return '';
  //   }

  //   String extractStatusName() {
  //     var status = json['properties']['Status'];
  //     if (status != null && status['status'] != null) {
  //       return status['status']['name'] ?? '';
  //     }
  //     return '';
  //   }

  //   String extractTaskId() {
  //     return json['id'] ?? '';
  //   }

  //   String extractDescription() {
  //     var descriptionList = json['properties']['Summary']['rich_text'];
  //     if (descriptionList != null && descriptionList.isNotEmpty) {
  //       var description = descriptionList[0]['plain_text'];
  //       if (description != null && description.isNotEmpty) {
  //         return description;
  //       }
  //     }
  //     return '';
  //   }

  //   String extractAssigneeEmail() {
  //     var assigneeList = json['properties']['Assignee`'];
  //     if (assigneeList != null && assigneeList['people'] != null) {
  //       List<dynamic> emails = assigneeList['people'].map((assignee) {
  //         return assignee['person']['email'] ?? '';
  //       }).toList();
  //       return emails.join(', ');
  //     }
  //     return '';
  //   }

  //   String extractPriority() {
  //     var priority = json['properties']['Priority'];
  //     if (priority != null && priority['select'] != null) {
  //       return priority['select']['name'] ?? 'Not set';
  //     }
  //     return 'Not set';
  //   }

  //   return Task_model(
  //     taskName: extractTaskName(),
  //     statusName: extractStatusName(),
  //     email: extractAssigneeEmail(),
  //     priority: extractPriority(),
  //     Description: extractDescription(),
  //     task_id: extractTaskId(),
  //   );
  // }
}
