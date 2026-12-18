<h1 align="center">luckystar</h1>

<p align="center"><strong>Count reps with your iPhone. Track the whole workout with Apple Watch.</strong></p>

<p align="center">
  <a href="docs/apple-platforms.md"><img src="assets/badge-ios.svg" alt="iOS 17+" height="22"></a>
  <a href="docs/apple-platforms.md"><img src="assets/badge-watchos.svg" alt="watchOS 10+" height="22"></a>
  <a href="docs/tech-stack.md"><img src="assets/badge-swiftui.svg" alt="UI SwiftUI" height="22"></a>
  <a href="docs/tech-stack.md"><img src="assets/badge-xcode.svg" alt="IDE Xcode" height="22"></a>
</p>

<p align="center">
  <strong>English</strong> ·
  <a href="docs/i18n/README.zh-CN.md">简体中文</a> ·
  <a href="docs/i18n/README.ja.md">日本語</a> ·
  <a href="docs/i18n/README.ko.md">한국어</a> ·
  <a href="docs/i18n/README.es.md">Español</a>
</p>

<p align="center">
  <a href="docs/product.md">Product</a> ·
  <a href="apps/ios/README.md">iPhone</a> ·
  <a href="apps/watchos/README.md">Apple Watch</a> ·
  <a href="docs/architecture.md">Architecture</a> ·
  <a href="ci/README.md">CI/CD</a> ·
  <a href="docs/README.md">Docs</a>
</p>

![A squat workout on two devices. The iPhone counts rep six, the watch shows elapsed time and heart rate, and the recap shows 24 reps across three sets.](assets/training-preview.svg)

<p align="center"><sub>Interface concept in Simplified Chinese · Sample data</sub></p>

## From the first squat to the last set

**Position your iPhone.** Choose the front or rear camera and prop the phone upright at your side. Make sure your hips, knees, and ankles are in view. Your watch keeps time for the whole workout while the phone counts reps in the current set.

**Someone walks past after rep six.** The counter pauses at six when a second person enters the frame. Stand upright again to resume. This keeps two partial movements from counting as one squat.

**The camera counted seven. You did eight.** Correct the count before saving the set. Three sets of eight give you 24 reps in your recap. Select a muscle group to see which exercises and sets contributed to it.

## Features

| During your workout | After your workout |
| --- | --- |
| **[Workout tracking](docs/modules/recording.md)** · Check time and heart rate on your wrist. See daily activity on your phone. | **[Training history](docs/modules/planning.md)** · Review weekly sets by muscle group and reuse a previous plan. |
| **[Form guidance](docs/modules/coach.md)** · Check camera placement and follow the rep counter. Muscle group estimates come from the exercise you select. | **[Avatars and teams](docs/modules/community.md)** · Dress up your avatar and choose what to share with teammates. |
| **[Manual logging](apps/ios/README.md)** · Record a set without a watch, camera access, or an internet connection. | **[Meal planning](docs/modules/nutrition.md)** · Filter recipes by ingredients and dietary restrictions. Adjust serving sizes and build a single shopping list. |
| **[Equipment and weight](docs/modules/equipment.md)** · Pick a dumbbell exercise and confirm the weight and unit before logging a set. | **[Daily overview](docs/modules/body-model.md)** · Review training and meal entries, then choose a recipe for the time of day. |

## Where your data goes

Workout video stays on your iPhone, along with the counts you confirm. [Optional image recognition](services/inference/README.md) sends only the photo you select and approve for that request. Apple Watch saves the workout to Apple Health. [Private backup](services/sync/README.md) is off by default. If you opt in, version 1 accepts only confirmed bodyweight squat sets. Sharing with a team requires a separate confirmation.

## Engineering guide

**Target platforms** · iOS 17+ and watchOS 10+<br>
**Development** · Xcode, Swift, and SwiftUI

The detailed guides below are in Simplified Chinese.

- [Design guidelines](DESIGN.md) · [Architecture](docs/architecture.md) · [Technology choices](docs/tech-stack.md) · [Repository layout](docs/README.md)
- [Free Apple accounts and SDKs](docs/apple-platforms.md) · [Counting and sync rules](packages/training-core/README.md)
- [CI/CD](ci/README.md) · [Device testing](docs/verification.md) · [Assets](assets/README.md)

Provisioning profiles for an [Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account) expire after seven days. Check that both apps launch before a live demo.
