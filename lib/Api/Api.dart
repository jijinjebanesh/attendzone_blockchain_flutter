import 'dart:convert';
import 'package:attendzone_bc/helper_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
//import '../auth/facedetectionview.dart';
import '../models/attendance_model.dart';

final client = http.Client();
String globalMessage = '';
String devUrl = "http://192.168.1.22:5000";
//String devUrl = "https://api.immanuel.qzz.io";
String baseUrl = "https://attendzone-backend.onrender.com";

class Get {
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('userid');
  }

  Future<String?> getClassId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('classId');
  }
}

class Api {
  Future<SharedPreferences> _getPrefs() async {
    return await SharedPreferences.getInstance();
  }

  Future<String> userIpAddress() async {
    try {
      final response = await http.get(
        Uri.parse('https://api64.ipify.org?format=json'),
      );
      if (response.statusCode == 200) {
        print(json.decode(response.body)["ip"]);
        return json.decode(response.body)["ip"];
      } else {
        throw Exception('Failed to get IP address');
      }
    } catch (e) {
      throw Exception('Failed to get IP address: $e');
    }
  }

  Future<bool> login(String userid, String password) async {
    try {
      //String ip = await userIpAddress();
      // String? authToken = await Get().getToken();

      // if (authToken == null) {
      //   throw Exception('Authorization token not found');
      // }

      var url = Uri.parse('$devUrl/api/auth/login');
      print("Loading...............qw4qw.4q324.423.");
      var body = jsonEncode({'email': userid, 'password': password});

      var response = await http.post(
        url,
        headers: <String, String>{'Content-Type': 'application/json'},
        body: body,
      );

      if (response.statusCode == 200) {
        print('Login successful');
        final Map<String, dynamic> data = json.decode(response.body);

        if (data.containsKey('user') && data.containsKey('token')) {
          final prefs = await _getPrefs();

          final String token = data['token'] ?? '';
          final String userid = data["user"]['id'] ?? '';
          final String username = data["user"]['name'] ?? '';
          final String role = data["user"]['role'] ?? '';
          final String email = data["user"]['email'] ?? '';
          final String profileBase64 = data["user"]['profilePic'] ?? '';
          final String classId = data["user"]['classId'] ?? '';

          await prefs.setString('userid', userid);
          await prefs.setString('classId', classId);
          await prefs.setString('username', username);
          await prefs.setString('email', email);
          await prefs.setString('token', token);
          await prefs.setString('profile', profileBase64);
          await prefs.setString('role', role);

          if (profileBase64.isNotEmpty) {
            await prefs.setString('profile', profileBase64);
          }

          globalMessage = '';
          return true;
        } else {
          globalMessage = 'Invalid response format';
          return false;
        }
      } else {
        final Map<String, dynamic> errorData = json.decode(response.body);
        globalMessage = errorData['message'] ?? 'Unknown error occurred';
        print(globalMessage);
        print('Response body: ${response.body}');
        return false;
      }
    } catch (e) {
      print('Error during login: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> fetchData(String userId) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      final response = await http.get(
        Uri.parse('$devUrl/api/v1/users?id=$userId'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        for (var user in data) {
          String base64EncodedProfile = user['profile'];
          var profileBytes = base64.decode(base64EncodedProfile);
          user['profile'] = profileBytes;
        }
        return List<Map<String, dynamic>>.from(data);
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }

  Future<List<Map<String, dynamic>>> fetchIP(String userId) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      final response = await http.get(
        Uri.parse('$devUrl/api/v1/users?id=$userId'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
      );

      if (response.statusCode == 200) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final List<dynamic> data = json.decode(response.body);
        for (var user in data) {
          String dbip = user['ip'];
          prefs.setString('dip', dbip);
        }
        return List<Map<String, dynamic>>.from(data);
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }
}

class StudentApi {
  Future<List<dynamic>> fetchStudentSchedule() async {
    try {
      String? classId = await Get().getClassId();
      // if (authToken == null) {
      //   throw Exception('Authorization token not found');
      // }

      final response = await http.get(
        Uri.parse('$devUrl/api/student/schedule/class/$classId'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          //  'Authorization': authToken,
        },
      );

      if (response.statusCode == 200) {
        final List<dynamic> schedule = json.decode(response.body);
        return schedule;
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }
}

class AttendanceApi {
  Future<bool> autoMarkAttendanceStudents(BuildContext context) async {
    try {
      String? authToken = await Get().getToken();
      String? userId = await Get().getUserId();
      String? classId = await Get().getClassId();

      if (authToken == null || userId == null || classId == null) {
        throw Exception("Missing authentication data");
      }

      // 1️⃣ Fetch Schedule
      final scheduleResponse = await http.get(
        Uri.parse('$devUrl/api/student/schedule/class/$classId'),
        headers: {
          'Content-Type': 'application/json',
          //'Authorization': 'Bearer $authToken',
        },
      );

      if (scheduleResponse.statusCode != 200) {
        throw Exception("Failed to fetch schedule");
      }

      final List<dynamic> schedule = json.decode(scheduleResponse.body);

      // 2️⃣ Get Current Day & Time
      final now = DateTime.now();

      const days = [
        "Monday",
        "Tuesday",
        "Wednesday",
        "Thursday",
        "Friday",
        "Saturday",
        "Sunday",
      ];

      String today = days[now.weekday - 1];
      int currentMinutes = now.hour * 60 + now.minute;

      Map<String, dynamic>? currentPeriod;

      // 3️⃣ Find Matching Period
      for (var period in schedule) {
        if (period['dayOfWeek'] == today) {
          List<String> start = period['startTime'].split(":");
          List<String> end = period['endTime'].split(":");

          int startMinutes = int.parse(start[0]) * 60 + int.parse(start[1]);
          int endMinutes = int.parse(end[0]) * 60 + int.parse(end[1]);

          if (currentMinutes >= startMinutes && currentMinutes <= endMinutes) {
            currentPeriod = period;
            break;
          }
        }
      }

      if (currentPeriod == null) {
        print("No class running now");
        return false;
      }
      print("Current class: ${currentPeriod['subject']}");
      // 4️⃣ Mark Attendance
      final attendanceResponse = await http.post(
        Uri.parse('$devUrl/api/student/class-attendance/$userId'),
        headers: {
          'Content-Type': 'application/json',
          //'Authorization': 'Bearer $authToken',
        },
        body: jsonEncode({
          "scheduleId": currentPeriod['_id'], //  correct period ID
          "ipAddress": await Api().userIpAddress(),
        }),
      );

      if (attendanceResponse.statusCode == 200) {
        print("Attendance marked for ${currentPeriod['subject']}");
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) {
            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    /// Success Icon
                    Container(
                      height: 80,
                      width: 80,
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_circle,
                        color: Colors.green,
                        size: 50,
                      ),
                    ),

                    const SizedBox(height: 20),

                    /// Title
                    const Text(
                      "IP Verified",
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 10),

                    /// Description
                    const Text(
                      "Your device IP has been successfully verified. You can now continue using the app.",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),

                    const SizedBox(height: 25),

                    /// Continue Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(context);
                        },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          "Continue",
                          style: TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
        return true;
      } else if (attendanceResponse.statusCode == 403) {
        EHelperFunctions.showSnackBar(context, "IP address mismatch. ");
        print("ip address mismatch: ${attendanceResponse.body}");
        return false;
      } else {
        print("Attendance failed: ${attendanceResponse.body}");
        return false;
      }
    } catch (e) {
      print("Auto attendance error: $e");
      return false;
    }
  }

  Future<bool> employecheckIn() async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }
      String? userId = await Get().getUserId();
      print(userId);
      var url = Uri.parse('$devUrl/api/attendance/check-in');
      var response = await http.post(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          // 'Authorization': authToken,
        },
        body: jsonEncode({
          "userId": userId,
          "ipAddress": await Api().userIpAddress(),
        }),
      );

      if (response.statusCode == 200) {
        print('Check-in successful');
        print(response.body);
        return true;
      } else {
        print('Failed to check in: ${response.statusCode}');
        print(response.body);
        return false;
      }
    } catch (e) {
      print('Error during check-in: $e');
      return false;
    }
  }
  
  Future<bool> employecheckOut() async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }
      String? userId = await Get().getUserId();
      print(userId);
      var url = Uri.parse('$devUrl/api/attendance/check-out');
      var response = await http.post(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          // 'Authorization': authToken,
        },
        body: jsonEncode({
          "userId": userId,
          "ipAddress": await Api().userIpAddress(),
        }),
      );

      if (response.statusCode == 200) {
        print('Check-in successful');
        print(response.body);
        return true;
      } else {
        print('Failed to check in: ${response.statusCode}');
        print(response.body);
        return false;
      }
    } catch (e) {
      print('Error during check-in: $e');
      return false;
    }
  }

  Future<List<dynamic>> fetchStudentAttendanceByDAte(String date) async {
    try {
      String? authToken = await Get().getToken();
      String? userId = await Get().getUserId();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      final response = await http.post(
        Uri.parse('$devUrl/api/student/attendance-by-date'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          // 'Authorization': authToken,
        },
        body: jsonEncode({"studentId": userId, "date": date}),
      );

      if (response.statusCode == 200) {
        final List<dynamic> attendance = json.decode(response.body);
        return attendance;
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }

  Future<bool> checkCurrentsubjectAttendance(String scheduleId) async {
    try {
      String? authToken = await Get().getToken();
      String? userId = await Get().getUserId();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      final response = await http.post(
        Uri.parse('$devUrl/api/student/attendance-current-subject-status'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          // 'Authorization': authToken,
        },
        body: jsonEncode({"studentId": userId, "scheduleId": scheduleId}),
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        print("Attendance status for schedule $scheduleId: ${data["status"]}");
        if (data["status"] == "Present") {
          return true;
        } else {
          return false;
        }
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }

  Future<double> fetchStudentAttendancePercentage() async {
    try {
      String? authToken = await Get().getToken();
      String? userId = await Get().getUserId();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      final response = await http.post(
        Uri.parse('$devUrl/api/student/attendance-percentage'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          // 'Authorization': authToken,
        },
        body: jsonEncode({"studentId": userId}),
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        final percentage = data["percentage"];
        if (percentage is num) {
          return percentage.toDouble() /
              100.0; // Convert to 0-1 range if needed
        }
        return double.tryParse(percentage.toString()) ?? 0.0;
      } else {
        throw Exception('Failed to load data');
      }
    } catch (e) {
      throw Exception('Failed to load data: $e');
    }
  }
}

class Atten {
  Future<void> updateData(String userId, String date, String timeIn) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      var url = Uri.parse('$devUrl/api/v1/attendance/mark');
      var response = await http.post(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
        body: jsonEncode({'id': userId, 'Date': date, 'TimeIn': timeIn}),
      );

      if (response.statusCode == 200) {
        print('Data updated successfully');
      } else {
        print('Failed to update data: ${response.statusCode}');
      }
    } catch (e) {
      print('Error updating data: $e');
    }
  }

  Future<void> getAttendance(String email, String date) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      var url = Uri.parse(
        '$devUrl/api/v1/attendance/show?email=$email&date=$date',
      );
      var response = await http.get(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
      );

      if (response.statusCode == 200) {
        dynamic decodedData = jsonDecode(response.body);
        final SharedPreferences prefs = await SharedPreferences.getInstance();

        // Handle both List and Map responses from the API
        if (decodedData is List) {
          // If it's a list, iterate through entries
          for (var entry in decodedData) {
            prefs.setString('time_in', entry['time_in'] ?? '');
            prefs.setString('time_out', entry['time_out'] ?? '');
            print("Time in: ${entry['time_in'] ?? 'N/A'}");
            print("Time out: ${entry['time_out'] ?? 'N/A'}");
          }
        } else if (decodedData is Map) {
          // If it's a map, handle single object
          prefs.setString('time_in', decodedData['time_in'] ?? '');
          prefs.setString('time_out', decodedData['time_out'] ?? '');
          print("Time in: ${decodedData['time_in'] ?? 'N/A'}");
          print("Time out: ${decodedData['time_out'] ?? 'N/A'}");
        }
      } else {
        print('Failed to fetch data: ${response.statusCode}');
      }
    } catch (e) {
      print('Error fetching attendance: $e');
    }
  }

  Future<void> updateTimeOut(String userId, String date, String timeout) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      var url = Uri.parse(
        '$devUrl/api/v1/attendance/update?id=$userId&date=$date',
      );
      var body = jsonEncode({"time_out": timeout});

      var response = await http.post(
        url,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
        body: body,
      );

      if (response.statusCode == 200) {
        print('Attendance updated successfully!');
      } else {
        print('Error updating attendance: ${response.statusCode}');
      }
    } catch (e) {
      print('Error updating time out: $e');
    }
  }

  Future<bool> checkUserIdExists(String userId) async {
    try {
      String? authToken = await Get().getToken();
      if (authToken == null) {
        throw Exception('Authorization token not found');
      }

      DateTime now = DateTime.now();
      var date = '${now.year}-${now.month}-${now.day}';

      var response = await http.post(
        Uri.parse('$devUrl/api/v1/user/checkAttendance'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': authToken,
        },
        body: jsonEncode({'id': userId, 'date': date}),
      );

      if (response.statusCode == 200) {
        if (response.body.isNotEmpty) {
          var data = json.decode(response.body);
          return data["exists"] ?? false;
        }
        return false;
      } else {
        return false;
      }
    } catch (e) {
      print('Error during checking user ID existence: $e');
      return false;
    }
  }
}

class ApiService {
  Future<List<AttendanceEntry>> fetchAttendanceData(String email) async {
    String? authToken = await Get().getToken();
    var url = Uri.parse('$devUrl/api/v1/attendance/attendance');
    var response = await http.post(
      url,
      body: jsonEncode({'email': email}),
      headers: <String, String>{
        'Content-Type': 'application/json',
        'Authorization': authToken!,
      },
    );
    if (response.statusCode == 200) {
      dynamic decodedData = jsonDecode(response.body);
      List<dynamic> data = decodedData is List ? decodedData : [decodedData];
      return data.map((entry) => AttendanceEntry.fromJson(entry)).toList();
    } else {
      throw Exception('Failed to fetch data');
    }
  }
}

/// Employee-specific attendance operations (Check-In/Check-Out)
class EmployeeAttendanceApi {
  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<String?> _getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('userid');
  }

  /// Check-In for employees
  Future<Map<String, dynamic>> checkIn({
    required String ipAddress,
    String? deviceId,
    double? faceConfidence,
  }) async {
    try {
      String? token = await _getToken();
      String? userId = await _getUserId();

      if (token == null || userId == null) {
        throw Exception('Missing authentication data');
      }

      final url = Uri.parse('$devUrl/api/attendance/check-in');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'userId': userId,
          'ipAddress': ipAddress,
          'deviceId': deviceId,
          'faceConfidence': faceConfidence ?? 0.95,
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return jsonDecode(response.body);
      } else {
        throw Exception('Check-in failed: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error during check-in: $e');
    }
  }

  /// Check-Out for employees
  Future<Map<String, dynamic>> checkOut({required String ipAddress}) async {
    try {
      String? token = await _getToken();
      String? userId = await _getUserId();

      if (token == null || userId == null) {
        throw Exception('Missing authentication data');
      }

      final url = Uri.parse('$devUrl/api/attendance/check-out');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
        body: jsonEncode({'userId': userId, 'ipAddress': ipAddress}),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return jsonDecode(response.body);
      } else {
        throw Exception('Check-out failed: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error during check-out: $e');
    }
  }

  /// Fetch attendance history for employee
  Future<List<Map<String, dynamic>>> getAttendanceHistory({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      String? token = await _getToken();
      String? userId = await _getUserId();

      if (token == null || userId == null) {
        throw Exception('Missing authentication data');
      }

      final queryParams = {
        'userId': userId,
        if (startDate != null) 'startDate': startDate.toIso8601String(),
        if (endDate != null) 'endDate': endDate.toIso8601String(),
      };

      final url = Uri.parse(
        '$devUrl/api/attendance/history',
      ).replace(queryParameters: queryParams);
      final response = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(
          data.map((entry) => entry as Map<String, dynamic>),
        );
      } else if (response.statusCode == 404) {
        return [];
      } else {
        throw Exception('Failed to fetch attendance history: ${response.body}');
      }
    } catch (e) {
      throw Exception('Error fetching attendance history: $e');
    }
  }

  /// Get today's attendance status
  Future<Map<String, dynamic>?> getTodayStatus() async {
    try {
      final today = DateTime.now();
      final startOfDay = DateTime(today.year, today.month, today.day);
      final endOfDay = DateTime(today.year, today.month, today.day, 23, 59, 59);

      final history = await getAttendanceHistory(
        startDate: startOfDay,
        endDate: endOfDay,
      );

      if (history.isNotEmpty) {
        return history.first;
      }
      return null;
    } catch (e) {
      throw Exception('Error fetching today status: $e');
    }
  }
}
