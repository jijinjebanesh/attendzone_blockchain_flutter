import 'package:attendzone_bc/routes.dart';
import 'package:attendzone_bc/theme/theme.dart';
import 'package:attendzone_bc/utils/sharedPrefs.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'Api/Api.dart';

void main() async {
  // Ensure Flutter binding is initialized
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize Firebase
  await Firebase.initializeApp();
  // Locking the orientation to portrait
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // // Request notification permissions
  // FirebaseMessaging messaging = FirebaseMessaging.instance;

  // NotificationSettings settings = await messaging.requestPermission(
  //   alert: true,
  //   badge: true,
  //   sound: true,
  // );

  // print('Permission granted: ${settings.authorizationStatus}');
  // // Get FCM token
  // String? FCMToken = await FirebaseMessaging.instance.getToken();
  // print("FCM Token: $FCMToken");

  // Load environment variables
  // await dotenv.load(fileName: '.env');
  await SharedPrefs().init();
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final String? token = prefs.getString('token');
  final bool tokenValid = token != null && !JwtDecoder.isExpired(token);
  final String? userid = prefs.getString('userid');
  print('userid: $userid');
  if (userid != null) {
    final bool isExist = await Atten().checkUserIdExists(userid);
    await prefs.setBool('isExist', isExist);
    print('status: $isExist');
  }
  // Set login flag based on token validity
  await prefs.setBool('login', tokenValid);

  // Run the app
  runApp(App(tokenValid: tokenValid));
}

final prefs = SharedPrefs().prefs;

class App extends StatelessWidget {
  final bool tokenValid;

  const App({super.key, required this.tokenValid});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: lightMode,
      darkTheme: darkMode,
      themeMode: ThemeMode.system,
      routerConfig: AppRoutes.createRouter(),
    );
  }
}
