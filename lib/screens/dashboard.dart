import 'dart:convert';
import 'package:attendzone_bc/Api/Api.dart';
import 'package:attendzone_bc/auth/face_attendance_verifier.dart';
import 'package:attendzone_bc/helper_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax/iconsax.dart';
import 'package:percent_indicator/circular_percent_indicator.dart';
import 'package:badges/badges.dart' as badges;
import 'package:shimmer/shimmer.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:attendzone_bc/models/attendance_model.dart';

// Import your project files
import '../models/task_model.dart';
import '../utils/taskCard.dart';
import '../api/taskApi.dart';
import '../api/chatApi.dart';

class MyHomePage extends StatefulWidget {
  final String title;

  const MyHomePage({super.key, required this.title});

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  // APIs
  final tasksApi _taskApi = tasksApi();
  final ChatApi _chatApi = ChatApi();
  final Api userApi = Api();
  final Atten _attenApi = Atten();
  final StudentApi _studentApi = StudentApi();
  final AttendanceApi _attendanceApi = AttendanceApi();

  // State Variables
  Future<List<Task_model>> _fetchTasksFuture = Future.value([]);
  final PageController _pageController = PageController(viewportFraction: 0.92);

  // Dynamic Data Containers
  String _firstName = "Loading...";
  String _email = "";
  String _timeIn = "--:--";
  String _timeOut = "--:--";
  double _attendancePercentage = 0.0;
  double _studentAttendancePercentage = 0.0;
  List<AttendanceEntry> _attendanceData = [];
  late DateTime _selectedDate = DateTime.now();
  double _totalHours = 0;
  int _attendancePercent = 0;
  int _notificationCount = 0;
  String _selectedFilter = 'All'; // Dropdown state
  bool _isCheckedIn = false;
  bool _isStudent = false;
  List<dynamic> _studentSchedule = [];
  Map<String, dynamic>? _currentClass;
  List<dynamic> _upcomingClasses = [];

  // For testing/debugging - set to true to simulate Monday
  static const bool _testMondayMode = true;

  @override
  void initState() {
    super.initState();
    _loadAllData();
  }

  Future<void> _loadAllData() async {
    // 1. Fetch role first
    await _fetchUserRole();

    if (_isStudent) {
      // For students: fetch schedule
      await _fetchStudentSchedule();
    } else {
      // For employees: fetch tasks
      setState(() {
        _fetchTasksFuture = _taskApi.fetchTasks();
      });
    }

    // 2. Fetch User Profile & Attendance concurrently
    await Future.wait([
      _fetchUserProfile(),
      _fetchAttendanceStatus(),
      _fetchMonthlyAttendance(),
      _fetchUnreadChatMessages(),
    ]);
  }

  Future<void> _fetchUserRole() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? role = prefs.getString('role');
      if (mounted) {
        setState(() {
          _isStudent =
              role?.toLowerCase() == 'student' || role?.toLowerCase() == 'true';
        });
      }
      debugPrint("User Role: $role, Is Student: $_isStudent");
    } catch (e) {
      debugPrint("Error fetching user role: $e");
      setState(() {
        _isStudent = false;
      });
    }
  }

  Future<void> _fetchStudentSchedule() async {
    try {
      final schedule = await _studentApi.fetchStudentSchedule();
      final SAttendancePercentage = await AttendanceApi()
          .fetchStudentAttendancePercentage();
      setState(() {
        _studentAttendancePercentage = SAttendancePercentage;
      });
      if (mounted) {
        setState(() {
          _studentSchedule = schedule;
        });
        // Calculate current classes and check attendance
        _calculateCurrentAndUpcomingClasses();
      }
    } catch (e) {
      debugPrint("Error fetching student schedule: $e");
      _studentSchedule = [];
      if (mounted) {
        setState(() {
          _isCheckedIn = false;
        });
      }
    }
  }

  void _calculateCurrentAndUpcomingClasses() {
    try {
      // Use test Monday date if in test mode, otherwise use current time
      final now = _testMondayMode
          ? DateTime(2026, 2, 23, 9, 0) // Monday, Feb 23, 2026 at 9:00 AM
          : DateTime.now();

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

      _currentClass = null;
      _upcomingClasses = [];

      for (var period in _studentSchedule) {
        if (period['dayOfWeek'] == today) {
          List<String> start = period['startTime'].split(":");
          List<String> end = period['endTime'].split(":");

          int startMinutes = int.parse(start[0]) * 60 + int.parse(start[1]);
          int endMinutes = int.parse(end[0]) * 60 + int.parse(end[1]);

          // Check if this is the current class
          if (currentMinutes >= startMinutes && currentMinutes <= endMinutes) {
            _currentClass = period;
          } else if (currentMinutes < startMinutes) {
            // This is an upcoming class
            _upcomingClasses.add(period);
          }
        }
      }

      // If there's a current class, check attendance status
      if (_currentClass != null) {
        _checkCurrentClassAttendance();
      } else {
        setState(() {
          _isCheckedIn = false;
        });
      }

      // Sort upcoming classes by start time
      _upcomingClasses.sort((a, b) {
        List<String> startA = a['startTime'].split(":");
        List<String> startB = b['startTime'].split(":");
        int minutesA = int.parse(startA[0]) * 60 + int.parse(startA[1]);
        int minutesB = int.parse(startB[0]) * 60 + int.parse(startB[1]);
        return minutesA.compareTo(minutesB);
      });
    } catch (e) {
      debugPrint("Error calculating current/upcoming classes: $e");
      _currentClass = null;
      _upcomingClasses = [];
      setState(() {
        _isCheckedIn = false;
      });
    }
  }

  Future<void> _checkCurrentClassAttendance() async {
    try {
      if (_currentClass == null || _currentClass!['_id'] == null) {
        setState(() {
          _isCheckedIn = false;
        });
        return;
      }

      String scheduleId = _currentClass!['_id'];
      bool isAttended = await AttendanceApi().checkCurrentsubjectAttendance(
        scheduleId,
      );

      if (mounted) {
        setState(() {
          _isCheckedIn = isAttended;
        });
      }
    } catch (e) {
      debugPrint("Error checking current class attendance: $e");
      if (mounted) {
        setState(() {
          _isCheckedIn = false;
        });
      }
    }
  }

  // --- Data Fetching Methods ---

  Future<void> _fetchUserProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? storedName = prefs.getString('username');
      String? storedEmail = prefs.getString('email');
      String? storedProfile = prefs.getString('profile');
      print("Stored Profile: $storedProfile");
      print("$storedName is the stored Name");
      // If not in prefs, you might want to fetch from API using _userApi.fetchData(userId)
      // For now, we assume login saved these.
      if (mounted) {
        setState(() {
          _firstName = storedName ?? "User";
          _email = storedEmail ?? "";
        });
      }
    } catch (e) {
      debugPrint("Error loading user profile: $e");
    }
  }

  Future<void> _fetchAttendanceStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String email = prefs.getString('email') ?? '';

      // Use test Monday date if in test mode
      final now = _testMondayMode
          ? DateTime(2026, 2, 23) // Monday, Feb 23, 2026
          : DateTime.now();
      String date = DateFormat('yyyy-MM-dd').format(now);

      // Fetch from API
      await _attenApi.getAttendance(email, date);

      // Retrieve updated values from Prefs (Atten.getAttendance saves them there)
      String timeIn = prefs.getString('time_in') ?? '';
      String timeOut = prefs.getString('time_out') ?? '';

      // Calculate percentage (Mock logic: if checked in, 50%, if out 100%, or strictly based on hours)
      // For this example, we use a simple logic:
      double percent = 0.0;
      if (timeIn.isNotEmpty) percent = 0.5;
      if (timeOut.isNotEmpty) percent = 1.0;

      if (mounted) {
        setState(() {
          _timeIn = timeIn.isNotEmpty ? timeIn : "--:--";
          _timeOut = timeOut;
          _isCheckedIn = timeIn.isNotEmpty && timeOut.isEmpty;
          _attendancePercentage = percent;
        });
      }
    } catch (e) {
      debugPrint("Error fetching attendance: $e");
    }
  }

  Future<void> _fetchUnreadChatMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String email = prefs.getString('email') ?? '';
      if (email.isNotEmpty) {
        // Fetch real messages
        final messages = await ChatApi.getChatMessages(email);

        if (mounted) {
          setState(() {
            _notificationCount = messages.where((m) {
              // Handle both model objects and raw maps
              final readBy = m is Map
                  ? (m['readBy'] as List? ?? [])
                  : (m.readBy ?? []);

              // Check if email is in readBy list (handles both String list and Map list)
              final isRead = readBy.any((r) {
                if (r is Map) {
                  return r['reader'] == email;
                } else if (r is String) {
                  return r == email;
                }
                return false;
              });

              return !isRead;
            }).length;
          });
          print(
            _notificationCount.toString(),
          ); // Debug: print notification count
        }
      }
    } catch (e) {
      debugPrint("Error fetching notifications: $e");
    }
  }

  Future<void> _handleCheckInOut() async {
    final prefs = await SharedPreferences.getInstance();
    String userId = prefs.getString('userid') ?? '';

    // Use test Monday date if in test mode
    final now = _testMondayMode
        ? DateTime(2026, 2, 23, 9, 30) // Monday, Feb 23, 2026 at 9:30 AM
        : DateTime.now();

    String date = DateFormat('yyyy-MM-dd').format(now);
    String timeNow = DateFormat('HH:mm').format(now);

    try {
      if (_isStudent) {
        // For students: use autoMarkAttendanceStudents
        if (!_isCheckedIn) {
          final verified = await FaceAttendanceVerifier.verify(
            context: context,
            actionLabel: 'check in',
          );
          if (!verified) return;

          bool checkInResult = await _attendanceApi
              .autoMarkAttendanceStudents(context);
          setState(() {
            _isCheckedIn = checkInResult;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                checkInResult
                    ? "Checked In at $timeNow"
                    : "Check-in failed. Please try again.",
              ),
              backgroundColor: checkInResult ? Colors.green : Colors.red,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Check-out not available for student."),
            ),
          );
        }
      } else {
        // For employees: use employeCheckIn
        if (!_isCheckedIn) {
          final verified = await FaceAttendanceVerifier.verify(
            context: context,
            actionLabel: 'check in',
          );
          if (!verified) return;

          bool checkInResult = await AttendanceApi().employecheckIn();
          setState(() {
            _isCheckedIn = checkInResult;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                checkInResult
                    ? "Checked In at $timeNow"
                    : "Check-in failed. Please try again.",
              ),
              backgroundColor: checkInResult ? Colors.green : Colors.red,
            ),
          );
        } else {
          // Check Out
          final verified = await FaceAttendanceVerifier.verify(
            context: context,
            actionLabel: 'check out',
          );
          if (!verified) return;

          await _attenApi.updateTimeOut(userId, date, timeNow);
          setState(() {
            _isCheckedIn = false;
          });
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text("Checked Out at $timeNow")));
        }
      }
      _loadAllData(); // Refresh UI
    } catch (e) {
      debugPrint("Error during check-in/out: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Error: ${e.toString()}"),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _fetchMonthlyAttendance() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String email = prefs.getString('email') ?? '';
      if (email.isEmpty) return;

      _attendanceData = await ApiService().fetchAttendanceData(email);
      if (mounted) {
        await _calculateTotalHoursAndAttendance();
      }
    } catch (e) {
      debugPrint('Error fetching monthly attendance: $e');
      _attendanceData = [];
      _totalHours = 0;
      _attendancePercent = 0;
      _attendancePercentage = 0.0;
    }
  }

  Future<void> _calculateTotalHoursAndAttendance() async {
    try {
      int selectedMonth = _selectedDate.month;
      int selectedYear = _selectedDate.year;

      List<AttendanceEntry> attendanceForMonth = _attendanceData
          .where(
            (entry) =>
                entry.date.month == selectedMonth &&
                entry.date.year == selectedYear,
          )
          .toList();

      int totalMinutes = 0;

      if (attendanceForMonth.isEmpty) {
        // Nothing to process
        if (mounted) {
          setState(() {
            _totalHours = 0.0;
            _attendancePercentage = 0.0;
            _attendancePercent = 0;
          });
        }
        return;
      }

      // Safety: avoid processing an unexpectedly huge list
      const int maxProcessEntries = 10000;
      if (attendanceForMonth.length > maxProcessEntries) {
        debugPrint(
          'Warning: attendanceForMonth length ${attendanceForMonth.length} exceeds $maxProcessEntries. Truncating to avoid long processing.',
        );
        attendanceForMonth = attendanceForMonth.sublist(0, maxProcessEntries);
      }

      for (var entry in attendanceForMonth) {
        try {
          // Validate hour/minute ranges
          if (entry.timeIn.hour < 0 ||
              entry.timeIn.hour > 23 ||
              entry.timeOut.hour < 0 ||
              entry.timeOut.hour > 23 ||
              entry.timeIn.minute < 0 ||
              entry.timeIn.minute > 59 ||
              entry.timeOut.minute < 0 ||
              entry.timeOut.minute > 59) {
            debugPrint(
              'Skipping invalid time entry: ${entry.date} ${entry.timeIn.format(context)} -> ${entry.timeOut.format(context)}',
            );
            continue;
          }

          int inTotalMinutes = entry.timeIn.hour * 60 + entry.timeIn.minute;
          int outTotalMinutes = entry.timeOut.hour * 60 + entry.timeOut.minute;

          // Handle overnight shifts (e.g., in 22:00, out 02:00)
          if (outTotalMinutes < inTotalMinutes) {
            outTotalMinutes += 24 * 60;
          }

          int dayMinutes = outTotalMinutes - inTotalMinutes;

          if (dayMinutes <= 0) {
            // Nothing to add (same time or negative after validation)
            continue;
          }

          // Cap at 24 hours to prevent data errors
          if (dayMinutes > 24 * 60) {
            debugPrint(
              'Clamping excessive duration for ${entry.date}: $dayMinutes minutes',
            );
            dayMinutes = 24 * 60;
          }

          totalMinutes += dayMinutes;
        } catch (e) {
          debugPrint('Error processing attendance entry ${entry.date}: $e');
          continue;
        }
      }

      int expectedWorkingMinutes =
          8 * 60 * _getTotalWorkingDays(selectedMonth, selectedYear);

      double fraction = 0.0;
      if (expectedWorkingMinutes > 0) {
        fraction = (totalMinutes / expectedWorkingMinutes).clamp(0.0, 1.0);
      }

      int percentInt = (fraction * 100).toInt();

      if (mounted) {
        setState(() {
          _totalHours = totalMinutes / 60.0;
          _attendancePercentage = fraction;
          _attendancePercent = percentInt;
        });
      }
    } catch (e) {
      debugPrint('Error calculating attendance: $e');
      if (mounted) {
        setState(() {
          _totalHours = 0;
          _attendancePercentage = 0.0;
          _attendancePercent = 0;
        });
      }
    }
  }

  int _getTotalWorkingDays(int month, int year) {
    int totalDaysInMonth = DateTime(year, month + 1, 0).day;
    int totalWorkingDays = 0;
    for (int i = 1; i <= totalDaysInMonth; i++) {
      DateTime date = DateTime(year, month, i);
      if (date.weekday != DateTime.saturday &&
          date.weekday != DateTime.sunday) {
        totalWorkingDays++;
      }
    }
    return totalWorkingDays;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  // --- Schedule UI Methods ---

  Widget _buildCurrentClassCard(BuildContext context) {
    if (_currentClass == null) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey.shade700
                : Colors.grey[300]!,
          ),
        ),
        child: Center(
          child: Text(
            "No class scheduled for today",
            style: GoogleFonts.rubik(
              color: Theme.of(context).colorScheme.onSecondary,
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.orange.withOpacity(0.8), Colors.orange.shade600],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.orange.withOpacity(0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Iconsax.book, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Current Class",
                      style: GoogleFonts.rubik(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      _currentClass!['subject'] ?? "Unknown Subject",
                      style: GoogleFonts.rubik(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildClassInfo(
                "Staff",
                _currentClass!['teacherName'] ?? "N/A",
                Colors.white,
              ),
              _buildClassInfo(
                "Time",
                "${_currentClass!['startTime']} - ${_currentClass!['endTime']}",
                Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.orange,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: _handleCheckInOut,
            child: SizedBox(
              width: double.infinity,
              child: Text(
                _isCheckedIn ? "Already Checked In" : "Check In Now",
                textAlign: TextAlign.center,
                style: GoogleFonts.rubik(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassInfo(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.rubik(color: color.withOpacity(0.7), fontSize: 11),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.rubik(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Widget _buildUpcomingClassesSection(BuildContext context) {
    if (_upcomingClasses.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 25.0),
          child: Text(
            'Upcoming Classes',
            style: GoogleFonts.rubik(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ),
        const SizedBox(height: 12),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _upcomingClasses.length,
          itemBuilder: (context, index) {
            final classItem = _upcomingClasses[index];
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.grey.shade700
                      : Colors.grey[200]!,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Iconsax.calendar, color: Colors.blue, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          classItem['subject'] ?? "Unknown Subject",
                          style: GoogleFonts.rubik(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Iconsax.clock, size: 12, color: Colors.grey),
                            const SizedBox(width: 4),
                            Text(
                              "${classItem['startTime']} - ${classItem['endTime']}",
                              style: GoogleFonts.rubik(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Icon(
                              Iconsax.profile_2user,
                              size: 12,
                              color: Colors.grey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              classItem['teacherName'] ?? "N/A",
                              style: GoogleFonts.rubik(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  // --- UI Construction ---

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: _buildAppBar(context),
      body: RefreshIndicator(
        onRefresh: _loadAllData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeaderCard(context),
              const SizedBox(height: 25),
              if (_isStudent) ...[
                // Student View: Show schedule
                _buildCurrentClassCard(context),
                const SizedBox(height: 30),
                _buildUpcomingClassesSection(context),
              ] else ...[
                // Employee View: Show tasks
                _buildTaskSectionHeader(context),
                const SizedBox(height: 15),
                _buildTaskCarousel(context),
              ],
              const SizedBox(height: 30),
              if (!_isStudent) ...[
                _buildAttendanceWidget(context),
                const SizedBox(height: 14),
                _buildAttendanceAction(context),
              ],
              const SizedBox(height: 50),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppBar(
      // backgroundColor: isDark ? Colors.black : Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent, // or same as AppBar color
        statusBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark, // Android
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light, // iOS
      ),

      title: Text(
        'Dashboard',
        style: GoogleFonts.rubik(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
          fontSize: 24,
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16.0),
          child: IconButton(
            onPressed: () => context.push('/announcements'),
            icon: badges.Badge(
              showBadge: _notificationCount > 0,
              badgeContent: Text(
                '$_notificationCount',
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
              badgeStyle: const badges.BadgeStyle(badgeColor: Colors.red),
              child: Icon(
                Iconsax.message, // Changed to message icon for chat context
                color: Theme.of(context).colorScheme.onSurface,
                size: 26,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 20,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome,',
                style: GoogleFonts.rubik(
                  color: EHelperFunctions.isDarkMode(context)
                      ? Colors.grey[300]
                      : Colors.black87,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _firstName,
                  style: GoogleFonts.rubik(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 24,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _email.length > 25 ? "${_email.substring(0, 22)}..." : _email,
                  style: GoogleFonts.rubik(
                    color: EHelperFunctions.isDarkMode(context)
                        ? Colors.grey[300]
                        : Colors.black87,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          CircularPercentIndicator(
            radius: 38.0,
            animation: true,
            animationDuration: 1200,
            lineWidth: 8.0,
            percent: _isStudent
                ? _studentAttendancePercentage
                : _attendancePercentage,
            center: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _isStudent
                    ? Text(
                        "${(_studentAttendancePercentage * 100).toInt()}%",
                        style: GoogleFonts.rubik(
                          color: EHelperFunctions.isDarkMode(context)
                              ? Colors.white
                              : Colors.black87,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : Text(
                        "${(_attendancePercentage * 100).toInt()}%",
                        style: GoogleFonts.rubik(
                          color: EHelperFunctions.isDarkMode(context)
                              ? Colors.white
                              : Colors.black87,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                Text(
                  "Goal",
                  style: GoogleFonts.rubik(
                    fontSize: 9,
                    color: EHelperFunctions.isDarkMode(context)
                        ? Colors.grey[300]
                        : Colors.black87,
                  ),
                ),
              ],
            ),
            circularStrokeCap: CircularStrokeCap.round,
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey.shade700
                : Colors.grey[100]!,
            progressColor: Colors.orange,
          ),
        ],
      ),
    );
  }

  Widget _buildTaskSectionHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'My Tasks',
            style: GoogleFonts.rubik(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
          // Dropdown for filtering tasks
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.grey.shade700
                    : Colors.grey[300]!,
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedFilter,
                icon: Icon(
                  Iconsax.filter,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                style: GoogleFonts.rubik(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 13,
                ),
                onChanged: (String? newValue) {
                  setState(() {
                    _selectedFilter = newValue!;
                  });
                },
                items: <String>['All', 'In Progress', 'Not Started']
                    .map<DropdownMenuItem<String>>((String value) {
                      return DropdownMenuItem<String>(
                        value: value,
                        child: Text(value),
                      );
                    })
                    .toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskCarousel(BuildContext context) {
    return SizedBox(
      height: 240,
      child: FutureBuilder<List<Task_model>>(
        future: _fetchTasksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return buildShimmerEffect(context);
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                "Error loading tasks",
                style: GoogleFonts.rubik(color: Colors.red[400]),
              ),
            );
          }

          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return _buildEmptyState(context, "No tasks assigned");
          }

          // Filter Logic
          // final tasks = snapshot.data!.where((t) {
          //   if (_selectedFilter == 'All') return true;
          //   return t.statusName == _selectedFilter;
          // }).toList();

          // if (tasks.isEmpty) {
          //   return _buildEmptyState(context, "No $_selectedFilter tasks");
          // }
          final tasks = snapshot.data!
              .where(
                (t) =>
                    t.statusName == 'In Progress' ||
                    t.statusName == 'Not Started',
              )
              .toList();

          if (tasks.isEmpty) {
            return const Center(child: Text("No active tasks"));
          }
          return Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: tasks.length,
                  physics: const BouncingScrollPhysics(),
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 12.0),
                      child: TaskCard(task: tasks[index]),
                    );
                  },
                ),
              ),
              const SizedBox(height: 15),
              SmoothPageIndicator(
                controller: _pageController,
                count: tasks.length,
                effect: WormEffect(
                  activeDotColor: Colors.orange,
                  dotColor: Theme.of(context).brightness == Brightness.dark
                      ? Colors.grey.shade600
                      : Colors.black12,
                  dotHeight: 8,
                  dotWidth: 8,
                  spacing: 8,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Iconsax.clipboard_text,
            size: 40,
            color: Theme.of(context).colorScheme.onSecondary,
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: GoogleFonts.rubik(
              color: Theme.of(context).colorScheme.onSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceWidget(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? Colors.grey.shade700 : Colors.grey[200]!;
    final mutedText = isDark ? Colors.grey[300]! : Colors.grey[700]!;

    final checkInLabel = _timeIn.isEmpty || _timeIn == "--:--" ? "--:--" : _timeIn;
    final checkOutLabel =
        _timeOut.isEmpty || _timeOut == "--:--" ? "--:--" : _timeOut;
    final attendancePercentText = "${(_attendancePercentage * 100).toInt()}%";

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (_isCheckedIn ? Colors.orange : Colors.blue)
                      .withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _isCheckedIn ? Iconsax.clock : Iconsax.timer_1,
                  color: _isCheckedIn ? Colors.orange : Colors.blue,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Today's Attendance",
                  style: GoogleFonts.rubik(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (_isCheckedIn ? Colors.green : Colors.grey)
                      .withOpacity(0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _isCheckedIn ? "Active" : "Not Checked In",
                  style: GoogleFonts.rubik(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _isCheckedIn ? Colors.green : mutedText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildAttendanceStatTile(
                  context: context,
                  icon: Iconsax.login,
                  label: "Check In",
                  value: checkInLabel,
                  iconColor: Colors.blue,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildAttendanceStatTile(
                  context: context,
                  icon: Iconsax.logout,
                  label: "Check Out",
                  value: checkOutLabel,
                  iconColor: Colors.redAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildAttendanceStatTile(
                  context: context,
                  icon: Iconsax.chart_2,
                  label: "Progress",
                  value: attendancePercentText,
                  iconColor: Colors.orange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceStatTile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String value,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: iconColor.withOpacity(0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(height: 8),
          Text(
            label,
            style: GoogleFonts.rubik(
              fontSize: 11,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.grey[300]
                  : Colors.grey[700],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.rubik(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceAction(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.grey.shade700
              : Colors.grey[200]!,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _isCheckedIn
                  ? Colors.orange.withOpacity(0.15)
                  : Colors.blue.withOpacity(0.15),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              _isCheckedIn ? Iconsax.clock : Iconsax.login,
              color: _isCheckedIn ? Colors.orange : Colors.blue,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isCheckedIn ? "Checked In" : "Ready to Start?",
                  style: GoogleFonts.rubik(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: EHelperFunctions.isDarkMode(context)
                        ? Colors.white
                        : Colors.black87,
                  ),
                ),
                Text(
                  _isCheckedIn ? "Since $_timeIn" : "Mark your attendance",
                  style: GoogleFonts.rubik(color: Colors.grey, fontSize: 13),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _isCheckedIn ? Colors.redAccent : Colors.orange,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              elevation: 0,
            ),
            onPressed: _handleCheckInOut,
            child: Text(
              _isCheckedIn ? "Check Out" : "Check In",
              style: GoogleFonts.rubik(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildShimmerEffect(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: Colors.grey[300]!,
      highlightColor: Colors.grey[100]!,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        height: 200,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.white,
        ),
      ),
    );
  }
}
