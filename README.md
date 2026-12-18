<h1 align="center">Lymma</h1>

<p align="center"><strong>Count reps with your iPhone. Track the whole workout with Apple Watch.</strong></p>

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

![Exercise preview, workout time and a three-set recap across iPhone and Apple Watch.](assets/previews/training-preview.svg)

<p align="center"><sub>Interface concept in Simplified Chinese · Sample data</sub></p>

## Build a workout from different exercises

**Pick an exercise.** Add a bench press and dumbbell curls to your plan, or filter for cardio to find jump rope and jumping jacks.

**Preview a one-arm row.** The simulated counter pauses at six if someone walks across the frame. Resume to finish the seventh rep.

**Check the count.** Adjust the number in the review screen. Previewing a movement leaves your training history unchanged.

## Features

| During your workout | After your workout |
| --- | --- |
| **[Workout tracking](docs/modules/recording.md)** · Check time and heart rate on your wrist. See daily activity on your phone. | **[Training history](docs/modules/planning.md)** · Review weekly sets by muscle group and reuse a previous plan. |
| **[Form guidance](docs/modules/coach.md)** · Check camera placement and follow the rep counter. Muscle group estimates come from the exercise you select. | **[Avatars and teams](docs/modules/community.md)** · Dress up your avatar and choose what to share with teammates. |
| **[Manual logging](apps/ios/README.md)** · Record a set without a watch, camera access, or an internet connection. | **[Meal planning](docs/modules/nutrition.md)** · Filter recipes by ingredients and dietary restrictions. Adjust serving sizes and build a single shopping list. |
| **[Equipment and weight](docs/modules/equipment.md)** · Pick a dumbbell exercise and confirm the weight and unit before logging a set. | **[Daily overview](docs/modules/body-model.md)** · Review training and meal entries, then choose a recipe for the time of day. |

## Where your data goes

Workout video stays on your iPhone, along with the counts you confirm. [Optional image recognition](services/inference/README.md) sends only the photo you select and approve for that request. Apple Watch saves the workout to Apple Health. [Private backup](services/sync/README.md) is off by default. If you opt in, version 1 accepts only confirmed sets on its exercise allowlist. Sharing with a team requires a separate confirmation.

## Engineering guide

Open `apps/lymma.xcodeproj` in Xcode. The iPhone app previews eleven exercises and keeps existing local logging available for supported sets. Apple Watch has a foreground timer. Camera counting, Apple Health and device sync are planned. See the [setup guide](apps/README.md).

**Target platforms** · iOS 18+ and watchOS 11+<br>
**Development** · Xcode, Swift, and SwiftUI

The detailed guides below are in Simplified Chinese.

- [Design guidelines](DESIGN.md) · [Architecture](docs/architecture.md) · [Technology choices](docs/tech-stack.md) · [Repository layout](docs/README.md) · [Production readiness](docs/production/README.md)
- [Free Apple accounts and SDKs](docs/apple-platforms.md) · [Counting and sync rules](packages/training-core/README.md)
- [CI/CD](ci/README.md) · [Device testing](docs/verification.md) · [Assets](assets/README.md) · [Badges](assets/badges/README.md) · [Contributing](CONTRIBUTING.md)
