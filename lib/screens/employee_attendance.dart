import 'package:attendzone_bc/Api/Api.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:percent_indicator/circular_percent_indicator.dart';

class EmployeeAttendance extends StatefulWidget {
  const EmployeeAttendance({super.key});

  @override
  State<EmployeeAttendance> createState() => _EmployeeAttendanceState();
}

class _EmployeeAttendanceState extends State<EmployeeAttendance> {
  final EmployeeAttendanceApi _employeeAttendanceApi = EmployeeAttendanceApi();

  List<Map<String, dynamic>> _attendanceData = [];
  bool _isLoading = true;
  double _totalHours = 0;
  int _attendancePercent = 0;
  double _attendancePercentage = 0.0;
  late DateTime _selectedDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadAttendanceData();
  }

  Future<void> _loadAttendanceData() async {
    try {
      _attendanceData = await _employeeAttendanceApi.getAttendanceHistory();
      await _calculateTotalHoursAndAttendance();
    } catch (e) {
      debugPrint('Error loading attendance data: $e');
      _attendanceData = [];
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _calculateTotalHoursAndAttendance() async {
    try {
      int selectedMonth = _selectedDate.month;
      int selectedYear = _selectedDate.year;

      List<Map<String, dynamic>> attendanceForMonth = _attendanceData
          .where(
            (entry) =>
                (_getRecordDate(entry)?.month == selectedMonth) &&
                (_getRecordDate(entry)?.year == selectedYear),
          )
          .toList();

      if (attendanceForMonth.isEmpty) {
        if (mounted) {
          setState(() {
            _totalHours = 0.0;
            _attendancePercentage = 0.0;
            _attendancePercent = 0;
          });
        }
        return;
      }

      int totalMinutes = 0;
      for (var entry in attendanceForMonth) {
        final checkIn = _getCheckInDateTime(entry);
        final checkOut = _getCheckOutDateTime(entry);

        if (checkIn == null || checkOut == null) continue;

        int inTotalMinutes = checkIn.hour * 60 + checkIn.minute;
        int outTotalMinutes = checkOut.hour * 60 + checkOut.minute;

        if (outTotalMinutes < inTotalMinutes) {
          outTotalMinutes += 24 * 60;
        }

        int dayMinutes = outTotalMinutes - inTotalMinutes;
        if (dayMinutes > 0) {
          totalMinutes += dayMinutes;
        }
      }

      int expectedWorkingMinutes =
          8 * 60 * _getTotalWorkingDays(selectedMonth, selectedYear);
      double percentage = expectedWorkingMinutes > 0
          ? (totalMinutes / expectedWorkingMinutes).clamp(0.0, 1.0)
          : 0.0;

      if (mounted) {
        setState(() {
          _totalHours = totalMinutes / 60;
          _attendancePercentage = percentage;
          _attendancePercent = (percentage * 100).toInt();
        });
      }
    } catch (e) {
      debugPrint('Error calculating attendance: $e');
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

  void _onMonthYearSelected(DateTime newDate) {
    setState(() {
      _selectedDate = newDate;
    });
    _calculateTotalHoursAndAttendance();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(
          'Attendance History',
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
                    // Month Year Selector
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                          width: 1,
                        ),
                      ),
                      child: GestureDetector(
                        onTap: () async {
                          final selectedDate = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                            selectableDayPredicate: (DateTime date) {
                              return !date.isAfter(DateTime.now());
                            },
                          );
                          if (selectedDate != null) {
                            _onMonthYearSelected(selectedDate);
                          }
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('MMMM yyyy').format(_selectedDate),
                              style: GoogleFonts.rubik(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            Icon(
                              Iconsax.calendar,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 25),

                    // Attendance Overview Card
                    Container(
                      padding: const EdgeInsets.all(20),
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
                          // Circular Progress
                          CircularPercentIndicator(
                            radius: 60,
                            lineWidth: 6,
                            percent: _attendancePercentage,
                            center: Text(
                              '$_attendancePercent%',
                              style: GoogleFonts.rubik(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            progressColor: Colors.white,
                            backgroundColor: Colors.white.withOpacity(0.2),
                            circularStrokeCap: CircularStrokeCap.round,
                          ),
                          const SizedBox(width: 25),
                          // Stats
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Total Hours',
                                          style: GoogleFonts.rubik(
                                            fontSize: 12,
                                            color: Colors.white.withOpacity(
                                              0.8,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${_totalHours.toStringAsFixed(1)} hrs',
                                          style: GoogleFonts.rubik(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Days Present',
                                          style: GoogleFonts.rubik(
                                            fontSize: 12,
                                            color: Colors.white.withOpacity(
                                              0.8,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${_attendanceData.where((entry) => (_getRecordDate(entry)?.month == _selectedDate.month) && (_getRecordDate(entry)?.year == _selectedDate.year)).length}',
                                          style: GoogleFonts.rubik(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 25),

                    // Attendance Records
                    Text(
                      'Daily Records',
                      style: GoogleFonts.rubik(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildAttendanceList(),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildAttendanceList() {
    final monthRecords =
        _attendanceData
            .where(
              (entry) =>
                  (_getRecordDate(entry)?.month == _selectedDate.month) &&
                  (_getRecordDate(entry)?.year == _selectedDate.year),
            )
            .toList()
          ..sort((a, b) {
            final dateA = _getRecordDate(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final dateB = _getRecordDate(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return dateB.compareTo(dateA);
          });

    if (monthRecords.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40.0),
          child: Column(
            children: [
              Icon(
                Iconsax.clipboard_text,
                size: 60,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                'No attendance records for this month',
                style: GoogleFonts.rubik(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: monthRecords.length,
      itemBuilder: (context, index) {
        final record = monthRecords[index];
        final recordDate = _getRecordDate(record);
        final checkIn = _getCheckInDateTime(record);
        final checkOut = _getCheckOutDateTime(record);
        final duration = _calculateDuration(checkIn, checkOut);
        final status = (record['status'] as String?) ?? 'Present';
        final statusLower = status.toLowerCase();
        final statusColor = statusLower == 'present' ? Colors.green : Colors.orange;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline.withOpacity(0.5),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Iconsax.check, color: statusColor, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recordDate != null
                          ? DateFormat('EEEE, dd MMM').format(recordDate)
                          : 'Unknown date',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.rubik(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Iconsax.clock,
                          size: 14,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${_formatDateTimeAsTime(checkIn)} - ${_formatDateTimeAsTime(checkOut)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.rubik(
                              fontSize: 12,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$status • $duration',
                  style: GoogleFonts.rubik(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _calculateDuration(DateTime? start, DateTime? end) {
    if (start == null || end == null) return '--';

    int startMinutes = start.hour * 60 + start.minute;
    int endMinutes = end.hour * 60 + end.minute;

    if (endMinutes < startMinutes) {
      endMinutes += 24 * 60;
    }

    int durationMinutes = endMinutes - startMinutes;
    int hours = durationMinutes ~/ 60;
    int minutes = durationMinutes % 60;

    return '${hours}h ${minutes}m';
  }

  DateTime? _getRecordDate(Map<String, dynamic> record) {
    return _extractDateTime(record['date']) ??
        _extractDateTime(record['checkInTimestamp']) ??
        _extractDateTime(record['checkOutTimestamp']);
  }

  DateTime? _getCheckInDateTime(Map<String, dynamic> record) {
    return _extractDateTime(record['checkInTimestamp']) ??
        _extractDateTime(record['timeIn']) ??
        _extractDateTime(record['date']);
  }

  DateTime? _getCheckOutDateTime(Map<String, dynamic> record) {
    return _extractDateTime(record['checkOutTimestamp']) ??
        _extractDateTime(record['timeOut']);
  }

  DateTime? _extractDateTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is Map<String, dynamic>) {
      final dateString = raw[r'$date'];
      if (dateString is String) return DateTime.tryParse(dateString);
    }
    return null;
  }

  String _formatDateTimeAsTime(DateTime? dateTime) {
    if (dateTime == null) return '--:--';
    return DateFormat('hh:mm a').format(dateTime.toLocal());
  }
}
