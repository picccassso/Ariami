import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences sharedPrefs;

Future<void> initializeSharedPrefs() async {
  sharedPrefs = await SharedPreferences.getInstance();
}

Future<void> reloadSharedPrefs() => initializeSharedPrefs();
