import 'package:attendzone_bc/Api/project_chat_api.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax/iconsax.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Chat extends StatefulWidget {
  const Chat({super.key});

  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final ProjectChatApi _chatApi = ProjectChatApi();

  bool _isLoading = true;
  String? _error;
  String _search = '';
  String? _currentUserEmail;
  List<ProjectChatProject> _projects = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final prefs = await SharedPreferences.getInstance();
      final email = prefs.getString('email');
      final projects = await _chatApi.getProjects();

      if (!mounted) return;
      setState(() {
        _currentUserEmail = email;
        _projects = projects;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filtered = _projects.where((project) {
      if (_search.trim().isEmpty) return true;
      final q = _search.trim().toLowerCase();
      return project.title.toLowerCase().contains(q) ||
          project.description.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        title: Text(
          'Project Chat',
          style: GoogleFonts.rubik(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _buildSearchBox(context),
            const SizedBox(height: 12),
            _buildStatsCard(context, filtered.length),
            const SizedBox(height: 16),
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              _buildError(context)
            else if (filtered.isEmpty)
              _buildEmpty(context)
            else
              ...filtered.map((project) => _buildProjectTile(context, project)),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBox(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      onChanged: (value) => setState(() => _search = value),
      decoration: InputDecoration(
        hintText: 'Search projects...',
        prefixIcon: const Icon(Iconsax.search_normal),
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildStatsCard(BuildContext context, int visibleCount) {
    final scheme = Theme.of(context).colorScheme;
    final totalMembers = _projects.fold<int>(0, (sum, project) {
      return sum + project.teamMemberIds.length;
    });

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _Stat(
              label: 'Projects',
              value: '${_projects.length}',
            ),
          ),
          Expanded(
            child: _Stat(
              label: 'Visible',
              value: '$visibleCount',
            ),
          ),
          Expanded(
            child: _Stat(
              label: 'Members',
              value: '$totalMembers',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProjectTile(BuildContext context, ProjectChatProject project) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _projectAccent(project.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            context.push(
              '/Chat',
              extra: {
                'projectId': project.id,
                'projectName': project.title,
                'senderEmail': _currentUserEmail,
              },
            );
          },
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: scheme.outline.withValues(alpha: 0.18)),
              color: scheme.surface,
            ),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      project.title.isNotEmpty ? project.title[0].toUpperCase() : '?',
                      style: GoogleFonts.rubik(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.rubik(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        project.description.isEmpty
                            ? 'Team space for updates and decisions.'
                            : project.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.rubik(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Iconsax.people, size: 14, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Text(
                            '${project.teamMemberIds.length} members',
                            style: GoogleFonts.rubik(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                          _statusPill(project.status, scheme),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(Iconsax.arrow_right_3, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusPill(String status, ColorScheme scheme) {
    final active = status.toLowerCase() == 'active';
    final color = active ? Colors.green : scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: color.withValues(alpha: 0.15),
      ),
      child: Text(
        status,
        style: GoogleFonts.rubik(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 40),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: scheme.errorContainer.withValues(alpha: 0.4),
      ),
      child: Column(
        children: [
          Icon(Iconsax.warning_2, color: scheme.error, size: 30),
          const SizedBox(height: 8),
          Text(
            'Unable to load project chats',
            style: GoogleFonts.rubik(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _error ?? 'Unknown error',
            textAlign: TextAlign.center,
            style: GoogleFonts.rubik(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _load,
            icon: const Icon(Iconsax.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 64),
      child: Column(
        children: [
          Icon(Iconsax.message_search, size: 56, color: scheme.outline),
          const SizedBox(height: 12),
          Text(
            _search.isEmpty ? 'No chat projects available' : 'No projects match "$_search"',
            style: GoogleFonts.rubik(
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Color _projectAccent(String seed) {
    final hash = seed.hashCode.abs();
    const palette = [
      Color(0xFFF57C00),
      Color(0xFF00897B),
      Color(0xFF1565C0),
      Color(0xFFC2185B),
    ];
    return palette[hash % palette.length];
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;

  const _Stat({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: GoogleFonts.rubik(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: GoogleFonts.rubik(
            fontSize: 11,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
