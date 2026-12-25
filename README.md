# Fantail

Home exercises for small physiotherapy clinics: the physio sends a plan, the patient does it in front of the phone, and the camera counts each full movement.

[![The film: a paper fan opens with each movement that counts](media/preview.webp)](https://github.com/Khaled-Karam-DEV/fantail/raw/main/media/fantail.mp4)

*Press it to download the whole film: 32 seconds with sound, 5 MB.*

**[Try the demo in your browser](https://fantail-physio.vercel.app)**, no camera and no sign-up. What you do there stays in your browser.

![Fantail: home exercises, counted by the phone](media/cover.png)

It counts and shows movement. It does not diagnose or treat, and it is not a medical device.

## At a glance

| | |
| --- | --- |
| **For** | A physiotherapist with their own patients, and those patients at home |
| **The problem** | "Did you do your exercises?" "Sure." Nobody knows who did them, how far they got, or where it hurt |
| **Runs on** | Android. The web version is the demo only |
| **Built with** | Flutter and Dart, MoveNet on the phone, Supabase (Postgres) |
| **Tested** | Counting, screens, a real Postgres with people racing each other, the main path in Chrome and on an Android emulator |

## What is in it

- **The patient** puts the phone two metres away. With each movement a paper fan opens as far as the arm or leg goes. A full one is kept and counted. Half of one folds away and is not.
- **Three exercises:** side arm raise, side leg raise, knee straighten. All three turn around one joint, because one flat camera can see that well.
- **"It hurts"** is always on the screen. One tap stops the exercise, and the physio sees which movement it was, how far it went, and where it hurt.
- **The physio** writes the plan, gives the patient a code for their phone, and sees each week: which days were done, how far each movement went, and any pain first.
- **Can't see you?** If a part of the body is out of the picture, the counting stops and says which part.
- **No video is saved or sent.** The pictures are read on the phone and thrown away. The clinic gets the patient's name, what was done and when, how far each movement went, and where it hurt. Never a picture.
- **No signal?** The session is kept on the phone and sent later. Sending it twice changes nothing.
- **Reminders** come from the phone itself, on the days of the plan. They are set four weeks ahead each time the app is opened.
- **A demo without a camera or sign-up.** Rosa, an invented patient, moves from prepared movements. The code that counts them is the code that counts the camera.

## Run it

You need Flutter 3.44.

```sh
flutter pub get
flutter run              # an Android phone or emulator
flutter run -d chrome    # the web, demo only
```

Without keys the app holds the demo only. In its menu, "Count me" counts you with your own camera instead of Rosa. That works on Android.

### The real side

This needs Docker and Node.

```sh
npx supabase start       # a Supabase on this computer; prints its address and its publishable key
cp .env.example .env     # and fill in the two values
flutter run --dart-define-from-file=.env
```

From an Android emulator this computer is `http://10.0.2.2:47651`. Both values are public, a service key belongs nowhere in here.

A clinic of your own needs a Supabase project with:

- the migration: `npx supabase login`, `npx supabase link`, then `npx supabase db push --remote`. Do not push `config.toml`, it is for this computer
- **anonymous sign-ins switched on**. Patients sign in without an e-mail or a password, their code connects the phone. Supabase advises a captcha against masses of such sign-ins. This app can't answer one yet, so with it switched on nobody could sign in
- confirmed e-mails for physios. The app has no page to sign up as one, so make the account in Supabase. The first sign-in asks for the clinic's name

The publishable key is public, so anybody who has it can also sign up by e-mail and open a clinic of their own. They see nobody else's patients.

## The database

One migration in `supabase/migrations`. The app cannot write to any table. It calls functions that check who is asking, and the important rules are held by the tables themselves:

- A finished session keeps its own copy of what was asked. It stays the same when the plan changes later.
- Each session has an id made on the phone, so the same one sent twice, or by two requests at once, is there once.
- A patient reads only their own file, a physio only their own patients.
- A code works once, for seven days. Wrong codes are limited, and so are sessions: thirty a day for one patient, sixty when it hurts. The rest is taken later.
- Deleting a patient deletes everything the clinic has about them. The copy on their own phone goes the next time it is opened with signal.

## Tests

```sh
dart run tool/check.dart                    # format, analyze, unit and widget tests, guard
dart run tool/check.dart database           # the migration and its rules on an empty Postgres (Docker)
dart run tool/check.dart browser            # the main path in Chrome (chromedriver)
flutter test integration_test -d <device>   # the main path on Android
```

The counting is tested with good, half, fast, slow and shaky movements, and with the readings of a real person from a video. The demo keeps its rules in Dart and the real side keeps them in SQL, so one list of cases runs against both.

`film/shoot.dart` films the real app frame by frame, out of a widget test.

## Good to know

- **No iPhone version was built or tested.** Flutter could make one; this project never tried.
- **The camera was never tested with a person standing in front of a real phone.** It was tested on an Android emulator, with a video of a real person as its camera.
- The numbers are about right, not exact, so they are rounded to 5 degrees. Nobody compared them with a clinical tool.
- Somebody who stands almost on the same spot as the patient can be mistaken for them.
- Speed was measured on an emulator, not on a real phone. A phone that is too slow to count is told so, and nothing is counted.
- A voice counts along. The code calls the phone's own voice; nobody has listened to it on a real phone yet.
- The web version is the demo only. The camera counting is not in it. Built with keys it also shows the doors to the real side, but nobody tested those in a browser.
- The web version brings its own font, which has Latin letters. Names in other alphabets show as boxes there. On Android they are right.
- The physio gets no push message. Pain is at the top of their list when they open the app.
- One physio for each account. A clinic where two share patients would need more.
- The clinic and everybody in it are invented.
- A release build is signed with the debug key of the computer that made it. That is for trying out, not for a store, and a build from another computer does not install over it.
- The real side was run on a local Supabase only. Only the demo is online, and there is no app file to download here: to try it, build it.
- The code is under the [MIT licence](LICENSE): use it as you like and keep the copyright line. The parts by others, below, keep their own licences.

## Other people's work

- [MoveNet Thunder](https://www.kaggle.com/models/google/movenet), Google, Apache License 2.0. It finds the body in the picture, on the phone.
- [Atkinson Hyperlegible Next](https://www.brailleinstitute.org/freefont/), Braille Institute, SIL Open Font License 1.1 (`assets/fonts/OFL.txt`).
- "[Jumping jacks and burpees](https://commons.wikimedia.org/wiki/File:Jumping_jacks_and_burpees.webm)" by Taco fleur, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). `test/real/jumping_jacks.txt` holds only the positions of the joints from 14 seconds of it, and is under the same licence.
