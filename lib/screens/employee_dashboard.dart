import 'package:attendzone_bc/api/taskApi.dart';
import 'package:attendzone_bc/api/Api.dart';
import 'package:attendzone_bc/auth/face_attendance_verifier.dart';
import 'package:attendzone_bc/models/task_model.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shimmer/shimmer.dart';

class EmployeeDashboard extends StatefulWidget {
  const EmployeeDashboard({super.key});

  @override
  State<EmployeeDashboard> createState() => _EmployeeDashboardState();
}

class _EmployeeDashboardState extends State<EmployeeDashboard> {
  final tasksApi _taskApi = tasksApi();
  final Atten _attenApi = Atten();
  final EmployeeAttendanceApi _employeeAttendanceApi = EmployeeAttendanceApi();

  String _employeeName = "Loading...";
  Future<List<Task_model>> _fetchTasksFuture = Future.value([]);
  bool _isLoading = true;
  int _completedTasks = 0;
  int _totalTasks = 0;
  String _timeIn = "--:--";
  String _timeOut = "--:--";
  bool _isCheckedIn = false;
  bool _isAttendanceClosedForToday = false;
  double _attendancePercentage = 0.0;

  final Map<String, Color> priorityColors = {
    'High': Colors.red,
    'Medium': Colors.orange,
    'Low': Colors.green,
  };

  final Map<String, Color> statusColors = {
    'Not Started': Colors.grey,
    'In Progress': Colors.blue,
    'Completed': Colors.green,
  };

  @override
  void initState() {
    super.initState();
    _loadEmployeeData();
  }

  Future<void> _loadEmployeeData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString('username') ?? "Employee";

      setState(() {
        _employeeName = name;
        _fetchTasksFuture = _taskApi.fetchTasks();
      });
      await _fetchAttendanceStatus();

      // Load tasks and calculate stats
      final tasks = await _taskApi.fetchTasks();
      setState(() {
        _totalTasks = tasks.length;
        _completedTasks = tasks
            .where((task) => task.statusName == 'Completed')
            .length;
      });
    } catch (e) {
      debugPrint("Error loading employee data: $e");
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _fetchAttendanceStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String email = prefs.getString('email') ?? '';
      String date = DateFormat('yyyy-MM-dd').format(DateTime.now());

      // Keep existing call for compatibility with older endpoints/prefs.
      if (email.isNotEmpty) {
        await _attenApi.getAttendance(email, date);
      }

      DateTime now = DateTime.now();
      final startOfDay = DateTime(now.year, now.month, now.day);
      final endOfDay = DateTime(now.year, now.month, now.day, 23, 59, 59);
      final todayLogs = await _employeeAttendanceApi.getAttendanceHistory(
        startDate: startOfDay,
        endDate: endOfDay,
      );

      DateTime? earliestCheckIn;
      DateTime? latestCheckOut;

      for (final log in todayLogs) {
        final checkIn = _extractLogDateTime(log, [
          'checkInTimestamp',
          'checkInTime',
          'timeIn',
          'date',
        ]);
        final checkOut = _extractLogDateTime(log, [
          'checkOutTimestamp',
          'checkOutTime',
          'timeOut',
        ]);

        if (checkIn != null &&
            (earliestCheckIn == null || checkIn.isBefore(earliestCheckIn))) {
          earliestCheckIn = checkIn;
        }

        if (checkOut != null &&
            (latestCheckOut == null || checkOut.isAfter(latestCheckOut))) {
          latestCheckOut = checkOut;
        }
      }

      String fallbackIn = prefs.getString('time_in') ?? '';
      String fallbackOut = prefs.getString('time_out') ?? '';

      final timeIn = earliestCheckIn != null
          ? DateFormat('HH:mm').format(earliestCheckIn.toLocal())
          : (fallbackIn.isNotEmpty ? fallbackIn : "--:--");
      final timeOut = latestCheckOut != null
          ? DateFormat('HH:mm').format(latestCheckOut.toLocal())
          : (fallbackOut.isNotEmpty ? fallbackOut : "--:--");

      final bool checkedIn = timeIn != "--:--" && timeOut == "--:--";
      final bool attendanceClosed = timeIn != "--:--" && timeOut != "--:--";
      double percent = 0.0;
      if (timeIn != "--:--") percent = 0.5;
      if (timeOut != "--:--") percent = 1.0;

      if (!mounted) return;
      setState(() {
        _timeIn = timeIn;
        _timeOut = timeOut;
        _isCheckedIn = checkedIn;
        _isAttendanceClosedForToday = attendanceClosed;
        _attendancePercentage = percent;
      });
    } catch (e) {
      debugPrint("Error fetching attendance in employee dashboard: $e");
    }
  }

  DateTime? _extractLogDateTime(
    Map<String, dynamic> log,
    List<String> preferredKeys,
  ) {
    for (final key in preferredKeys) {
      final raw = log[key];
      if (raw is String) {
        final parsed = DateTime.tryParse(raw);
        if (parsed != null) return parsed;
      } else if (raw is Map<String, dynamic>) {
        final dateString = raw[r'$date'];
        if (dateString is String) {
          final parsed = DateTime.tryParse(dateString);
          if (parsed != null) return parsed;
        }
      }
    }
    return null;
  }

  Future<void> _handleCheckInOut() async {
    String timeNow = DateFormat('HH:mm').format(DateTime.now());

    try {
      // Always refresh first to avoid duplicate check-in/check-out attempts.
      await _fetchAttendanceStatus();
      if (!mounted) return;

      if (_isAttendanceClosedForToday) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Today's check-in and check-out are already completed."),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final verified = await FaceAttendanceVerifier.verify(
        context: context,
        actionLabel: !_isCheckedIn ? 'check in' : 'check out',
      );
      if (!verified) return;

      if (!_isCheckedIn) {
        // Guard check-in if already present for today.
        if (_timeIn != "--:--") {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("Already checked in at $_timeIn"),
              backgroundColor: Colors.orange,
            ),
          );
          return;
        }

        final response = await _employeeAttendanceApi.checkIn(
          ipAddress: await Api().userIpAddress(),
        );
        final checkInResult = response.isNotEmpty;

        if (mounted) {
          setState(() {
            _isCheckedIn = checkInResult;
          });
        }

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
        final response = await _employeeAttendanceApi.checkOut(
          ipAddress: await Api().userIpAddress(),
        );
        final isCheckedOut = response.isNotEmpty;

        if (mounted) {
          setState(() {
            _isCheckedIn = !isCheckedOut;
          });
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isCheckedOut
                  ? "Checked Out at $timeNow"
                  : "Check-out failed. Please try again.",
            ),
            backgroundColor: isCheckedOut ? Colors.green : Colors.red,
          ),
        );
      }

      await _fetchAttendanceStatus();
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

  Future<void> _updateTaskStatus(Task_model task, String newStatus) async {
    try {
      // Update task status via API using the correct task_id field
      await _taskApi.updateTaskStatus(task.task_id, newStatus);

      // Refresh task list
      _fetchTasksFuture = _taskApi.fetchTasks();
      setState(() {
        _fetchTasksFuture = _taskApi.fetchTasks();
      });

      final tasks = await _taskApi.fetchTasks();
      setState(() {
        _completedTasks = tasks
            .where((t) => t.statusName == 'Completed')
            .length;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Task updated to $newStatus'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('Error updating task: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(
          'Dashboard',
          style: GoogleFonts.rubik(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Welcome Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Theme.of(context).colorScheme.primary,
                            Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.8),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.3),
                            blurRadius: 10,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Iconsax.user,
                              size: 30,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Welcome Back!',
                                  style: GoogleFonts.rubik(
                                    fontSize: 12,
                                    color: Colors.white.withOpacity(0.8),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _employeeName,
                                  style: GoogleFonts.rubik(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 25),

                    // Quick Stats
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatCard(
                            title: 'Total Tasks',
                            value: '$_totalTasks',
                            icon: Iconsax.task_square,
                            color: Colors.blue,
                            context: context,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildStatCard(
                            title: 'Completed',
                            value: '$_completedTasks',
                            icon: Iconsax.tick_circle,
                            color: Colors.green,
                            context: context,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildStatCard(
                            title: 'Pending',
                            value: '${_totalTasks - _completedTasks}',
                            icon: Iconsax.timer_1,
                            color: Colors.orange,
                            context: context,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 30),
                    _buildAttendanceWidget(context),
                    const SizedBox(height: 24),

                    // Assigned Tasks Section
                    Text(
                      'Assigned Tasks',
                      style: GoogleFonts.rubik(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Horizontal Scrollable Task Cards
                    FutureBuilder<List<Task_model>>(
                      future: _fetchTasksFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return _buildShimmerTaskCards();
                        }

                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Error loading tasks',
                              style: GoogleFonts.rubik(color: Colors.red),
                            ),
                          );
                        }

                        final tasks = snapshot.data ?? [];
                        if (tasks.isEmpty) {
                          return Container(
                            height: 180,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outline.withOpacity(0.5),
                                width: 1,
                              ),
                            ),
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Iconsax.clipboard_text,
                                    size: 50,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No tasks assigned yet',
                                    style: GoogleFonts.rubik(
                                      fontSize: 14,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: List.generate(
                              tasks.length,
                              (index) => Padding(
                                padding: EdgeInsets.only(
                                  right: index == tasks.length - 1 ? 0 : 12,
                                ),
                                child: _buildTaskCard(context, tasks[index]),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 30),

                    // By Status Section
                    Text(
                      'Tasks by Status',
                      style: GoogleFonts.rubik(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),

                    FutureBuilder<List<Task_model>>(
                      future: _fetchTasksFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return Column(
                            children: List.generate(
                              2,
                              (index) => Padding(
                                padding: const EdgeInsets.only(bottom: 12.0),
                                child: Shimmer.fromColors(
                                  baseColor: Colors.grey[300]!,
                                  highlightColor: Colors.grey[100]!,
                                  child: Container(
                                    height: 80,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        final tasks = snapshot.data ?? [];
                        final statusGroups = <String, List<Task_model>>{
                          'Not Started': [],
                          'In Progress': [],
                          'Completed': [],
                        };

                        for (var task in tasks) {
                          statusGroups[task.statusName]?.add(task);
                        }

                        return Column(
                          children: statusGroups.entries
                              .map(
                                (entry) => Padding(
                                  padding: const EdgeInsets.only(bottom: 16.0),
                                  child: _buildStatusGroup(
                                    context,
                                    entry.key,
                                    entry.value,
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    required BuildContext context,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.rubik(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: GoogleFonts.rubik(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceWidget(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? Colors.grey.shade700 : Colors.grey.shade300;
    final mutedText = isDark ? Colors.grey[300]! : Colors.grey[700]!;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor.withOpacity(0.6), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isCheckedIn ? Iconsax.clock : Iconsax.timer_1,
                size: 18,
                color: _isCheckedIn ? Colors.orange : Colors.blue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Today's Attendance",
                  style: GoogleFonts.rubik(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (_isCheckedIn ? Colors.green : Colors.grey)
                      .withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _isCheckedIn ? 'Checked In' : 'Not Checked In',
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
                child: _buildAttendanceTile(
                  context: context,
                  icon: Iconsax.login,
                  label: 'In',
                  value: _timeIn,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildAttendanceTile(
                  context: context,
                  icon: Iconsax.logout,
                  label: 'Out',
                  value: _timeOut,
                  color: Colors.redAccent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildAttendanceTile(
                  context: context,
                  icon: Iconsax.chart_2,
                  label: 'Progress',
                  value: "${(_attendancePercentage * 100).toInt()}%",
                  color: Colors.orange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: _isAttendanceClosedForToday
                ? Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.green.withOpacity(0.25)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Iconsax.tick_circle, size: 18, color: Colors.green),
                        const SizedBox(width: 8),
                        Text(
                          'Attendance Completed',
                          style: GoogleFonts.rubik(
                            fontWeight: FontWeight.w600,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),
                  )
                : ElevatedButton.icon(
                    onPressed: _handleCheckInOut,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isCheckedIn ? Colors.redAccent : Colors.orange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    icon: Icon(_isCheckedIn ? Iconsax.logout : Iconsax.login, size: 18),
                    label: Text(
                      _isCheckedIn ? 'Check Out' : 'Check In',
                      style: GoogleFonts.rubik(fontWeight: FontWeight.w600),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceTile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.rubik(
              fontSize: 10,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.rubik(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskCard(BuildContext context, Task_model task) {
    final color = priorityColors[task.priority] ?? Colors.grey;
    final statusColor = statusColors[task.statusName] ?? Colors.grey;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withOpacity(0.5),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Color Top Bar
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title
                Text(
                  task.taskName,
                  style: GoogleFonts.rubik(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),

                // Status Dropdown
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.2),
                      width: 1,
                    ),
                  ),
                  child: DropdownButton<String>(
                    value: task.statusName,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    onChanged: (String? newValue) {
                      if (newValue != null && mounted) {
                        _updateTaskStatus(task, newValue);
                      }
                    },
                    items: ['Not Started', 'In Progress', 'Completed'].map((
                      String value,
                    ) {
                      return DropdownMenuItem<String>(
                        value: value,
                        child: Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: statusColors[value],
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              value,
                              style: GoogleFonts.rubik(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 10),

                // Priority & Meta
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Priority
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            task.priority == 'High'
                                ? Iconsax.warning_2
                                : task.priority == 'Medium'
                                ? Iconsax.minus
                                : Iconsax.arrow_down_1,
                            size: 12,
                            color: color,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            task.priority ?? '',
                            style: GoogleFonts.rubik(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Days left (mock)
                    Text(
                      '3 days',
                      style: GoogleFonts.rubik(
                        fontSize: 10,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
  }

  Widget _buildStatusGroup(
    BuildContext context,
    String status,
    List<Task_model> tasks,
  ) {
    final statusColor = statusColors[status] ?? Colors.grey;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withOpacity(0.5),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
              border: Border(
                bottom: BorderSide(
                  color: statusColor.withOpacity(0.3),
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  status,
                  style: GoogleFonts.rubik(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${tasks.length}',
                    style: GoogleFonts.rubik(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Tasks List
          if (tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'No tasks in this status',
                style: GoogleFonts.rubik(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Column(
              children: List.generate(tasks.length, (index) {
                final task = tasks[index];
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          border: Border.all(color: statusColor, width: 2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: status == 'Completed'
                            ? Icon(Iconsax.verify, size: 16, color: statusColor)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              task.taskName,
                              style: GoogleFonts.rubik(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            if (task.Description.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  task.Description,
                                  style: GoogleFonts.rubik(
                                    fontSize: 11,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: priorityColors[task.priority]?.withOpacity(
                            0.15,
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          task.priority ?? '',
                          style: GoogleFonts.rubik(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: priorityColors[task.priority],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }

  Widget _buildShimmerTaskCards() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(
          3,
          (index) => Padding(
            padding: EdgeInsets.only(right: index == 2 ? 0 : 12),
            child: Shimmer.fromColors(
              baseColor: Colors.grey[300]!,
              highlightColor: Colors.grey[100]!,
              child: Container(
                width: 280,
                height: 200,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
