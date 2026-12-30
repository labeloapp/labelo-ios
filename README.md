# Labelo

An iPhone app for everything NFC: scan any tag, write links, Wi-Fi, contacts and more, change what a chip does, and read travel cards, passports and Amiibo. It also scans and makes QR codes. It is for everyone, and it works fully with VoiceOver and the largest text.

## Building with Xcode

```bash
brew install xcodegen
```

```bash
xcodegen
```

Then open `LabeloApp.xcodeproj`. The project file is generated and isn't committed.

## Trying it in the simulator

The simulator has no NFC, so a stand-in tag is used. Choose what is on it with a launch argument:

`-simulatedTag blank`, `label`, `expired`, `text`, `link`, `call`, `contact`, `wifi`, `event`, `unformatted`, `timeout`, `occupied`, `locked`, `suica`, `amiibo`, `brush`, `spool` or `secret`

## What is on a tag

1. A standard text record: the name, then the details on the next line. Any NFC app can read it.
2. A standard link, contact, calendar, Wi-Fi, Bluetooth or other media record, when the label does something. Everything else, such as calls, places and shortcuts, is a link.
3. A small `labelo.app:l` record with the label's id and use-by date.

Tags made by version 1.0 can still be read.

## Changing chips

`TagChanger` changes a chip's own settings: password, scan counter and first set-up. It follows NXP's data sheets and only touches chips whose whole version answer it knows (`ChipFamily`). Every write is ordered so that moving away part way never loses the tag, and it never sets a limit on wrong passwords or locks the settings. `SimulatedNTAG213` follows the same rules, so the tests and the simulator use the real code.

A password is the first four bytes of the SHA-256 of what the person typed, or eight hex digits taken as they are.

`SecureTag` sets up NTAG 424 DNA links that change on every scan. The new keys go to the keychain before the chip is changed, so a tag can't end up with keys nobody has.

## What Labelo does by itself

After every scan can open links, run a shortcut and send the scan to a web address. Only web pages, places and profiles open without asking. Scans go to `https` addresses, or to `http` addresses on the home network.

## Introduction

It shows on the first launch, unless there are tags from an earlier version or the app was opened from Siri or a widget. To see it again, use Settings, or launch with `-hasSeenWelcome NO`.

## The sphere

`Orb.metal` draws it and `Orb.Life` moves it. It stands still with Reduce Motion or Low Power Mode on, when something covers it, and with Increase Contrast it is a plain circle. Building it needs Xcode's Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`).

## Asking for a review

`ReviewMoment` decides when: after five tags read or written, at least two days after the first, once for each version, and only when a result or the editor has just been closed. iOS has the last word and shows it at most three times a year.

## Ads

One Google banner is shown at the end of My tags. Debug builds use Google's test ad, and only release builds ask for real ones. Ads are muted and not personalised. Where consent is required, Google's form comes from the messages set up in AdMob under Privacy & messaging.

## Link to buy tags

The address is in `TagShop`. It is Labelo's own page, `labelo.supersonicbyte.com/tags`, which holds the affiliate links. Never put those links in the app itself unless Amazon has approved it. The page opens outside the app, and a note about the commission is shown with every link.

The link is where people may need a tag: the end of the introduction, an empty My tags, Write, Tools, Kinds of tags, Getting started, and after a problem that only another tag solves (`needsAnotherTag`).

## Widgets

`Labelo/Widgets` holds the Home Screen and Lock Screen widget and the Control Center buttons. It is its own target, `app.labelo.labelo.widgets`, so it needs its own provisioning profile. The Bazel build doesn't include it.
