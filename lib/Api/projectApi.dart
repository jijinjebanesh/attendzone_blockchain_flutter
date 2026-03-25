import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:attendzone_bc/models/project_model.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'Api.dart';

class ProjectApi {
  //final String devUrl = "https://api.immanuel.qzz.io";
  final String devUrl = "http://192.168.1.22:5000";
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

  /// Fetch all projects assigned to the current employee
  Future<List<Map<String, dynamic>>> getEmployeeProjects() async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      final url = Uri.parse('$devUrl/api/projects/');
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        List<Map<String, dynamic>> projects = [];

        for (var project in data) {
          // Fetch detailed task information for each project
          String projectId = project['_id'] ?? project['id'];
          int completedTasks = 0;
          int totalTasks = 0;

          try {
            final tasksUrl = Uri.parse('$devUrl/api/projects/$projectId/tasks');
            final tasksResponse = await http.get(
              tasksUrl,
              headers: {
                'Content-Type': 'application/json',
                'x-auth-token': 'Bearer $token',
              },
            );

            if (tasksResponse.statusCode == 200) {
              final List<dynamic> tasks = jsonDecode(tasksResponse.body);
              totalTasks = tasks.length;
              completedTasks = tasks.where((t) => t['status'] == 'Done').length;
            }
          } catch (e) {
            print('Error fetching tasks for project $projectId: $e');
          }

          // Calculate progress
          double progress = totalTasks > 0 ? completedTasks / totalTasks : 0.0;

          projects.add({
            'id': projectId,
            'title': project['title'] ?? 'Untitled Project',
            'description': project['description'] ?? '',
            'manager': project['managerId'] != null
                ? project['managerId']['name'] ?? 'Unknown'
                : 'Unassigned',
            'status': project['status'] ?? 'Active',
            'deadline': project['deadline'] != null
                ? DateTime.parse(project['deadline'].toString())
                : null,
            'progress': progress,
            'teamMembers':
                (project['teamMembers'] as List<dynamic>?)?.length ?? 0,
            'tasksTotal': totalTasks,
            'tasksCompleted': completedTasks,
            'color': _getProjectColor(projectId).value,
          });
        }

        return projects;
      } else {
        throw Exception('Failed to fetch projects: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error fetching employee projects: $e');
    }
  }

  /// Fetch a single project with all details
  Future<Map<String, dynamic>> getProjectDetails(String projectId) async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      final url = Uri.parse('$devUrl/api/projects/$projectId');
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token':  token,
        },
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> project = jsonDecode(response.body);

        // Fetch tasks for this project
        final tasksUrl = Uri.parse('$devUrl/api/projects/$projectId/tasks');
        final tasksResponse = await http.get(
          tasksUrl,
          headers: {
            'Content-Type': 'application/json',
            'x-auth-token':  token,
          },
        );

        List<dynamic> tasks = [];
        if (tasksResponse.statusCode == 200) {
          tasks = jsonDecode(tasksResponse.body);
        }

        return {
          ...project,
          'tasks': tasks,
          'color': _getProjectColor(projectId).value,
        };
      } else {
        throw Exception('Failed to fetch project details: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error fetching project details: $e');
    }
  }

  /// Get status color for a project
  Color _getProjectColor(String projectId) {
    // Use projectId hash to generate consistent color
    int hash = projectId.hashCode;
    List<Color> colors = [
      Color(0xFF6366F1),
      Color(0xFF8B5CF6),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
    ];
    return colors[hash % colors.length];
  }

  /// Legacy method for compatibility
  static Future<List<Project_model>> getUserProjects(String email) async {
    final devUrl = "https://api.immanuel.qzz.io";
    final url = Uri.parse('$devUrl/api/projects/');
    String? token = await Get().getToken();

    final response = await http.get(
      url,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final List data = jsonDecode(response.body);
      return data.map((e) => Project_model.fromSimpleJson(e)).toList();
    }

    if (response.statusCode == 404) {
      return [];
    }

    throw Exception('Failed to fetch projects');
  }

  /// Get all projects (admin view)
  Future<List<Project_model>> getProjects() async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      final url = Uri.parse('$devUrl/api/projects/');
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        List<dynamic> data = jsonDecode(response.body);
        List<Project_model> projects = data
            .map((item) => Project_model.fromSimpleJson(item))
            .toList();
        return projects;
      } else if (response.statusCode == 404) {
        return [];
      } else {
        throw Exception('Failed to fetch projects: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error fetching projects: $e');
    }
  }

  /// Add a chat message to a project (for team collaboration)
  Future<void> addChatMessage(
    String projectId,
    String sender,
    String message,
  ) async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      DateTime now = DateTime.now();
      String formattedDate = DateFormat('yyyy-MM-dd').format(now);
      String formattedTime = DateFormat('HH:mm:ss').format(now);

      final url = Uri.parse('$devUrl/api/projects/$projectId/chat');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'projectId': projectId,
          'sender': sender,
          'message': message,
          'timestamp': DateTime.now().toIso8601String(),
        }),
      );

      if (response.statusCode != 201 && response.statusCode != 200) {
        throw Exception('Failed to send message: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error sending message: $e');
    }
  }

  /// Create a new project (manager/admin only)
  Future<Map<String, dynamic>> createProject(
    String title,
    String description,
    List<String> teamMembers,
  ) async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      final url = Uri.parse('$devUrl/api/projects/');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'title': title,
          'description': description,
          'teamMembers': teamMembers,
          'status': 'Active',
        }),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        throw Exception('Failed to create project: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error creating project: $e');
    }
  }

  /// Update project details
  Future<void> updateProject(
    String projectId,
    String? title,
    String? description,
    String? status,
  ) async {
    try {
      String? token = await _getToken();

      if (token == null) {
        throw Exception('Missing authentication token');
      }

      final url = Uri.parse('$devUrl/api/projects/$projectId');
      final response = await http.patch(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          if (title != null) 'title': title,
          if (description != null) 'description': description,
          if (status != null) 'status': status,
        }),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to update project: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error updating project: $e');
    }
  }
}
