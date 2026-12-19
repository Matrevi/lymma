<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lymma-logo-horizontal-dark.svg">
    <img src="assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>Plan your workout and what to eat afterward.</strong></p>

<p align="center">
  <strong>English</strong> ·
  <a href="docs/i18n/README.zh-CN.md">简体中文</a> ·
  <a href="docs/i18n/README.ja.md">日本語</a> ·
  <a href="docs/i18n/README.ko.md">한국어</a> ·
  <a href="docs/i18n/README.es.md">Español</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-overview-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="assets/previews/lymma-iphone/lymma-overview-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-overview-dark.jpg">
  <img src="assets/previews/lymma-iphone/lymma-overview-light.jpg" width="100%" alt="Lymma on iPhone with a space for your avatar, today’s metrics, exercises, meals, community and badges">
</picture>

<p align="center">
  <a href="assets/previews/lymma-iphone/lymma-home-light.png">Home</a> ·
  <a href="assets/previews/lymma-iphone/lymma-library.png">Training</a> ·
  <a href="assets/previews/lymma-iphone/lymma-nutrition.png">Meals</a> ·
  <a href="assets/previews/lymma-iphone/lymma-community.png">Community</a> ·
  <a href="assets/previews/lymma-iphone/lymma-profile.png">Profile</a> ·
  <a href="assets/previews/lymma-iphone/lymma-overview-dark.jpg">Dark mode</a>
</p>

<p align="center"><sub>Captured in the iPhone simulator. The app uses Simplified Chinese, sample records and AI-generated photos. <a href="assets/media/lymma-iphone-interactions.mp4">Watch the 29-second demo</a></sub></p>

## Try it on iPhone

**Plan a workout**

Set a weekly goal, then add jump rope and dumbbell curls to your plan. The [rep counter](assets/previews/lymma-iphone/lymma-camera.png) simulates a set. Review and correct the count before saving. Only supported exercises can be saved on your iPhone.

**Cook for two**

Pick pan-seared salmon from the 24 recipes and set dinner to two servings. The [shopping list](assets/previews/lymma-iphone/lymma-food-basket.png) now calls for 300 g of salmon. Only a confirmed meal counts toward your daily intake.

**Read a training story**

Read about [a runner’s first nonstop 5K](assets/previews/lymma-iphone/lymma-post-run.png), visit a climbing circle or browse the [badge collection](assets/previews/lymma-iphone/lymma-badges.png) in Profile. Meal entries and community activity last for one session. Posts stay on your device.

## Time a workout on Apple Watch

<img align="right" src="assets/previews/lymma-watch-timer.png" width="112" alt="The running timer with pause and end controls in the Apple Watch simulator">

Start the timer, pause between intervals and resume on your wrist. Confirming the end clears the timer.

The timer runs in the foreground. Heart rate, Apple Health and iPhone sync are still planned.

<br clear="right">

## Run locally

Open the project in Xcode with Swift 6. You can run it in a simulator without a signing team or a backend.

```sh
open apps/lymma.xcodeproj
```

Use `lymma` with an iPhone simulator (iOS 18+) or `lymma-watch` with an Apple Watch simulator (watchOS 11+). Press ⌘R to run and ⌘U to test. Run `make check` from the repository root for project checks.

[Setup](apps/README.md) · [iPhone guide](apps/ios/README.md) · [Apple Watch guide](apps/watchos/README.md) · [Product overview](docs/product.md)

<details>
<summary>Developer guides in Simplified Chinese</summary>

- [Design guidelines](DESIGN.md) · [Architecture](docs/architecture.md) · [Technology choices](docs/tech-stack.md) · [Repository layout](docs/README.md) · [Production readiness](docs/production/README.md)
- [Free Apple accounts and SDKs](docs/apple-platforms.md) · [Counting and sync rules](packages/training-core/README.md)
- [CI/CD](ci/README.md) · [Device testing](docs/verification.md) · [Assets](assets/README.md) · [Badges](assets/badges/README.md) · [Contributing](CONTRIBUTING.md)

</details>
