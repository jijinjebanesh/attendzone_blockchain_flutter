import 'package:attendzone_bc/screens/Projects.dart';
import 'package:attendzone_bc/screens/chat.dart';
import 'package:attendzone_bc/screens/chat_projects.dart';
import 'package:attendzone_bc/screens/media_viewer.dart';
import 'package:attendzone_bc/screens/home.dart';
import 'package:attendzone_bc/screens/login.dart';
import 'package:attendzone_bc/screens/profile.dart';
import 'package:go_router/go_router.dart';

import 'main.dart';

class AppRoutes {
  static GoRouter createRouter() {
    return GoRouter(
      initialLocation: prefs.getBool('login') ?? false ? '/home' : '/',
      //initialLocation: prefs.getBool('login') ?? false ? '/home' : '/',
      // errorPageBuilder: (context, state) {
      //   return MaterialPage(child: Scaffold(
      //     appBar: AppBar(title: Text('Error')),
      //     body: Center(child: Text('Page not found')),
      //   ));
      // },
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Login()),
        GoRoute(path: '/home', builder: (context, state) => const HomePage()),
        GoRoute(
          path: '/Projects',
          builder: (context, state) => const Projects(),
        ),
        GoRoute(path: '/Profile', builder: (context, state) => const Profile()),
        GoRoute(
          path: '/announcements',
          builder: (context, state) => const Chat(),
        ),
        GoRoute(
          path: '/media',
          builder: (context, state) {
            final extra = state.extra;
            String src = '';
            String? heroTag;
            if (extra is String) {
              src = extra;
            } else if (extra is Map) {
              src = (extra['src'] ?? '') as String;
              heroTag = (extra['heroTag'] ?? '') as String?;
            }
            return MediaViewer(source: src, heroTag: heroTag);
          },
        ),
        GoRoute(
          path: '/Chat',
          builder: (context, state) {
            final extra = state.extra;
            String projectId = '';
            String projectName = '';
            String? senderEmail;

            if (extra is Map) {
              projectId = (extra['projectId'] ?? '').toString();
              projectName = (extra['projectName'] ?? '').toString();
              senderEmail = extra['senderEmail']?.toString();
            } else if (extra is ChatScreen) {
              projectId = extra.projectId;
              projectName = extra.projectName;
              senderEmail = extra.senderEmail;
            }

            return ChatScreen(
              projectId: projectId,
              projectName: projectName,
              senderEmail: senderEmail,
            );
          },
        ),
      ],
    );
  }
}
