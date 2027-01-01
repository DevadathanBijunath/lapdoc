# The Android version

For phones where apps close by themselves, or everything is slow. Press one button and get the main problem in plain words, with one thing to try. It is small (about 0.3 MB) and made for Android 5 and newer, because old phones need it most.

So far it has been tested on one phone, a Samsung with Android 12. It has not been tried on a really old one yet. If something looks wrong on yours, please [open an issue](https://github.com/DevadathanBijunath/lapdoc/issues).

## Install it

1. On the phone, get `LapDoc-Android.apk` from [the latest release](https://github.com/DevadathanBijunath/lapdoc/releases/latest) and open it.
2. Android asks whether your browser may install apps. Allow it, and turn that off again afterwards if you like.
3. Google Play Protect may warn you, because LapDoc is not in the Play Store.

## What it can and can't do

- **Check my phone** looks at free space, memory, heat, the battery, the date, the Android version, Google Play services and WebView, a part many apps need. When WebView is broken, many apps close the moment they open.
- **An app keeps closing** opens the app you pick, notices when it closes again, and goes through what to try, one step at a time.
- **Make it faster** lists settings that can really help. You make every change yourself. It only opens the right screen.
- **Send this to a friend who helps** makes a short text with the answer. It goes only where you send it. It names the phone's model, but holds no accounts and no numbers that identify the phone.
- It can't force stop apps, clean memory or remove anything by itself. Android doesn't let apps do that, and "booster" apps that promise it rarely help.
- "I found nothing wrong" and "I'm not sure" are real answers.

It has no permission to use the internet. Two other permissions are in it: one to open Android's own "remove this app?" question, and one to see how long apps stay open. The second only works if you turn it on in Settings, and LapDoc works without it.

## Build it

It is plain Java without any libraries. You need a JDK and Android's command line tools with build tools 36 or newer.

```sh
android/build.sh   # tests the rules, then makes android/build/LapDoc.apk
```

That signs it with the trial key on your computer. Android only updates an app when both copies have the same key, so remove the downloaded LapDoc before you install your own.

The limits and the advice are all in [Rules.java](../android/src/io/github/devadathanbijunath/lapdoc/Rules.java).
