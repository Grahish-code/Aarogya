# ArogyaCharya

A personal diet-discipline advisor for your phone. You tell it your goal once. It does the maths, watches your day, remembers your promises and speaks up when you drift.

Built as a **personal app** (no server, no accounts). Everything is stored on your phone.

## What it does

- **Dashboard** with calories eaten vs target, **good / okay / bad calorie split**, protein, steps, calories burned from steps, net calories, today's live score, alerts, and the last 7 days as Healthy / Unfit.
- **Message bar at the bottom of the dashboard**: type `2 roti, dal, 1 cup chai` and it is logged with exact calories. Also understands `craving hot chocolate`, `gym 45 min`, `weight 72.5`, `paneer roll = 450 kcal`, `remember: I snack at 11 pm`, or any question.
- **Promises**: "No hot chocolate for 30 days". Every food you log and every craving you type is checked. A broken promise raises a **red banner on every screen** until the promise ends, with the break count, and the next craving gets "your break count is already 1".
- **12 am day scoring**: every finished day becomes **Healthy** or **Unfit** (or "Not logged") from a fixed formula, shown in the Progress tab.
- **Goal-tuned formula**: the AI picks the limits (how many bad calories are allowed, steps needed, score to pass) from your goal, for example "lose 2 kg in 30 days". All AI values are clamped to safe ranges. Without an AI key a goal-based formula is used.
- **Steps** from Health Connect (Android) or Apple Health (iPhone), no GPS, little battery.
- **Reminders** for meals, your promises and your usual craving hour.
- **AI coach with fallback**: Gemini, then Groq, then OpenRouter, then a model on your own PC, then a built-in offline coach. The app never breaks if the AI is down.

## How the work is split (so the AI cannot get the maths wrong)

| Done by code (always the same answer) | Done by the AI |
| --- | --- |
| Calories and protein targets (BMR / TDEE, safety floor) | Wording the advice: firm, personal, honest |
| Food calories (from `assets/foods.json`) | Tuning the formula limits to your goal (clamped) |
| Good / okay / bad classification | |
| Day score and Healthy / Unfit verdict | |
| Promise day counts and break counts | |
| Alerts (over budget, late-night pattern, low protein...) | |

## Setup

1. Install Flutter (3.27 or newer). Then, inside this folder, create the native Android / iOS projects (this keeps the Dart code as it is):

   ```
   flutter create --project-name arogyacharya --org com.example --platforms=android,ios .
   flutter pub get
   ```

2. **Paste your API keys** in `lib/config/api_keys.dart` (all optional, free tiers work). You can also paste them later in the app under Settings > AI coach.

3. **Android setup** (needed for steps and notifications)

   - `android/app/build.gradle(.kts)`: set `minSdk = 26` (Health Connect needs 26 or higher) and enable core library desugaring if the build asks for it:

     ```
     compileOptions { isCoreLibraryDesugaringEnabled = true }
     dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }
     ```

   - `android/app/src/main/kotlin/.../MainActivity.kt`: extend `FlutterFragmentActivity`:

     ```kotlin
     import io.flutter.embedding.android.FlutterFragmentActivity
     class MainActivity : FlutterFragmentActivity()
     ```

   - `android/app/src/main/AndroidManifest.xml`: inside `<manifest>` add

     ```xml
     <uses-permission android:name="android.permission.ACTIVITY_RECOGNITION"/>
     <uses-permission android:name="android.permission.health.READ_STEPS"/>
     <uses-permission android:name="android.permission.health.READ_DISTANCE"/>
     <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
     <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
     <queries>
       <package android:name="com.google.android.apps.healthdata"/>
       <intent><action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/></intent>
     </queries>
     ```

     and inside the main `<activity>` add

     ```xml
     <intent-filter>
       <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/>
     </intent-filter>
     ```

     and inside `<application>` add these two receivers so scheduled reminders survive a reboot:

     ```xml
     <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
     <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
       <intent-filter>
         <action android:name="android.intent.action.BOOT_COMPLETED"/>
         <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
       </intent-filter>
     </receiver>
     ```

   - On the phone, install **Health Connect** if it is not built in (Android 14+ has it), and have a step source writing to it (Google Fit, Samsung Health, a watch...).

4. **iPhone setup**

   - Open `ios/Runner.xcworkspace` in Xcode, add the **HealthKit** capability to the Runner target.
   - In `ios/Runner/Info.plist` add:

     ```xml
     <key>NSHealthShareUsageDescription</key>
     <string>ArogyaCharya reads your steps and walking distance.</string>
     <key>NSHealthUpdateUsageDescription</key>
     <string>ArogyaCharya does not write health data.</string>
     ```

5. Run: `flutter run`

## Check the code

```
flutter analyze
flutter test
```

`test/logic_test.dart` covers the calorie maths, the day-scoring formula and its hard limits, AI-value clamping, promise counting and matching, food search and the message parser.

## Good to know

- **The 12 am verdict**: phones do not reliably run code at exactly midnight. The app scores every finished day when you open it (and at midnight if it is open), and catches up on any days it missed. A reminder at 12:05 am tells you the day has been scored.
- **Timezone** for reminders is set in `lib/config/app_config.dart` (`Asia/Kolkata`).
- **Food data** in `assets/foods.json` holds typical values per common serving (roughly in line with standard Indian food composition tables, but not copied from them). Edit or add rows freely. Foods you add in the app are saved on the phone.
- **Free AI model names change.** If a provider keeps failing with "model not found", update the names in `lib/config/api_keys.dart`.
- **Safety**: the calorie target never goes below 1500 kcal (men) / 1200 kcal (women), the deficit is capped at 25% of maintenance and the loss pace at 0.75 kg a week. The app is for adults and is general guidance, not medical advice.
- **Package versions** in `pubspec.yaml` were chosen to match the APIs used (`flutter_local_notifications` 19, `health` 13). If you upgrade them, check their changelogs.
