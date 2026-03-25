import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/task_model.dart';
import 'Api.dart';

//String devUrl = "https://api.immanuel.qzz.io";
String devUrl = "http://192.168.1.22:5000";
class tasksApi {
  Future<SharedPreferences> _getPrefs() async {
    return await SharedPreferences.getInstance();
  }

  Future<String?> _getToken() async {
    final prefs = await _getPrefs();
    return prefs.getString('token');
  }

  Future<String?> _getUserId() async {
    final prefs = await _getPrefs();
    return prefs.getString('userid');
  }

  /// Fetch all tasks for the current employee from the backend
  Future<List<Task_model>> fetchTasks() async {
    String? token = await _getToken();
    String? userId = await _getUserId();

    if (token == null || userId == null) {
      throw Exception('Missing authentication data');
    }

    // Fetch all projects first, then get tasks for each project.
    final projectsUrl = Uri.parse('$devUrl/api/projects/');
    final projectsResponse = await http.get(
      projectsUrl,
      headers: {
        'Content-Type': 'application/json',
        'x-auth-token': token,
      },
    );

    if (projectsResponse.statusCode == 401 || projectsResponse.statusCode == 403) {
      throw Exception('Session expired. Please log in again.');
    }

    // Backend outage (e.g., 502) should not crash task loading UI.
    if (projectsResponse.statusCode >= 500) {
      debugPrint(
        'Projects API unavailable (${projectsResponse.statusCode}): ${projectsResponse.body}',
      );
      return [];
    }

    if (projectsResponse.statusCode != 200) {
      throw Exception(
        'Failed to fetch projects (${projectsResponse.statusCode})',
      );
    }

    final dynamic decodedProjects = jsonDecode(projectsResponse.body);
    final List<dynamic> projects = decodedProjects is List
        ? decodedProjects
        : (decodedProjects is Map<String, dynamic> &&
                decodedProjects['projects'] is List)
            ? decodedProjects['projects'] as List<dynamic>
            : [];

    List<Task_model> allTasks = [];

    // Fetch tasks for each project.
    for (var project in projects) {
      String projectId = project['_id'] ?? project['id'];
      final tasksUrl = Uri.parse('$devUrl/api/projects/$projectId/tasks');

      final tasksResponse = await http.get(
        tasksUrl,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
      );

      if (tasksResponse.statusCode == 200) {
        final dynamic decodedTasks = jsonDecode(tasksResponse.body);
        final List<dynamic> tasks = decodedTasks is List
            ? decodedTasks
            : (decodedTasks is Map<String, dynamic> &&
                    decodedTasks['tasks'] is List)
                ? decodedTasks['tasks'] as List<dynamic>
                : [];

        allTasks.addAll(
          tasks.map((taskJson) {
            return Task_model.fromJson(taskJson);
          }).toList(),
        );
      } else {
        debugPrint(
          'Skipping tasks for project $projectId (${tasksResponse.statusCode})',
        );
      }
    }

    return allTasks;
  }

  /// Update task status for an employee
  Future<void> updateTaskStatus(String taskId, String newStatus) async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      // Map UI status to backend status format
      final statusMap = {
        'Not Started': 'To Do',
        'In Progress': 'In Progress',
        'Completed': 'Done',
      };

      final mappedStatus = statusMap[newStatus] ?? newStatus;

      final url = Uri.parse('$devUrl/api/projects/tasks/$taskId/status');
      final response = await http.patch(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
        body: jsonEncode({'status': mappedStatus}),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to update task status: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error updating task status: $e');
    }
  }

  /// Log work hours for a task (timesheet)
  Future<void> logWorkHours(
    String projectId,
    double hoursSpent,
    String description,
  ) async {
    try {
      String? token = await _getToken();
      String? userId = await _getUserId();

      if (token == null || userId == null) {
        throw Exception('Missing authentication data');
      }

      final url = Uri.parse('$devUrl/api/projects/timesheets/log');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
        body: jsonEncode({
          'userId': userId,
          'projectId': projectId,
          'hoursSpent': hoursSpent,
          'description': description,
          'date': DateTime.now().toIso8601String(),
        }),
      );

      if (response.statusCode != 201 && response.statusCode != 200) {
        throw Exception('Failed to log work hours: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error logging work hours: $e');
    }
  }
}
