# Fantail

Home exercises for small physiotherapy clinics. The physio sends a plan, the patient does it in front of the phone, and the camera counts each repetition.

**In progress.** The demo, both sides of the app, counting with the camera on Android and the database are there. Not published yet.

It counts and shows movement. It does not diagnose or treat.

## Start it

```
flutter pub get
flutter run
```

No keys, no account.

## Check it

```
dart run tool/check.dart
```

Checks the format, the analyzer, the tests and that no secret is in the repo. `dart run tool/check.dart web apk` also builds both.

The icons are drawn by the app's own fan: `flutter test tool/icons.dart`.

## Other people's work

- [MoveNet Thunder](https://www.kaggle.com/models/google/movenet), Google, Apache License 2.0. It finds the body in the picture, on the phone.
- [Atkinson Hyperlegible Next](https://www.brailleinstitute.org/freefont/), Braille Institute, SIL Open Font License 1.1 (`assets/fonts/OFL.txt`).
