<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lymma-logo-horizontal-dark.svg">
    <img src="assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center">
  <strong>English</strong> ·
  <a href="docs/i18n/README.zh-CN.md">简体中文</a> ·
  <a href="docs/i18n/README.ja.md">日本語</a> ·
  <a href="docs/i18n/README.ko.md">한국어</a> ·
  <a href="docs/i18n/README.es.md">Español</a>
</p>

<p align="center"><strong>Plan your workout with Mochi on iPhone. Track sets and runs on Apple&nbsp;Watch.</strong></p>

<p align="center">
  <a href="packages/training-core/README.md"><img src="assets/badges/badge-swift.svg" alt="Swift 6"></a>
  <a href="docs/tech-stack.md"><img src="assets/badges/badge-swiftui.svg" alt="SwiftUI"></a>
  <a href="apps/README.md"><img src="assets/badges/badge-xcode.svg" alt="Xcode"></a>
  <a href="docs/verification.md"><img src="assets/badges/badge-xctest.svg" alt="XCTest"></a>
  <a href="apps/ios/README.md"><img src="assets/badges/badge-ios.svg" alt="iOS 18+"></a>
  <a href="apps/watchos/README.md"><img src="assets/badges/badge-watchos.svg" alt="watchOS 11+"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/stargazers"><img src="assets/badges/badge-star.svg" alt="See who starred Lymma on Gitee"></a>
  <a href="https://gitee.com/huangyaozeng5201/lymma/members"><img src="assets/badges/badge-fork.svg" alt="Browse Lymma forks on Gitee"></a>
</p>

<p align="center">
  <a href="#quick-start">Quick&nbsp;start</a> ·
  <a href="DESIGN.md">Design</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-hero-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="assets/previews/lymma-iphone/lymma-hero-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-hero-dark.jpg">
  <img src="assets/previews/lymma-iphone/lymma-hero-light.jpg" width="100%" alt="Lymma with Mochi on the track, the iPhone workout screen and an Apple Watch with a black sport band showing rep 8 of set 3">
</picture>

<p align="center">
  <sub>Simplified Chinese UI · <a href="#iphone">iPhone</a> test captures · Static <a href="#apple-watch">Apple&nbsp;Watch</a> previews · Sample data and AI-generated photos</sub>
</p>

[Pair a Debug iPhone with the Mac LAN backend](docs/production/mac-lan.md)

## iPhone

“I have 20 minutes. What can I fit in?” Type a message to Mochi or hold the microphone to talk in Chinese. Start a workout from the same screen, check your calendar and meals in Health, or browse the Social feed for running ideas.

<picture>
  <source media="(max-width: 640px)" srcset="assets/previews/lymma-iphone/lymma-tour-compact.jpg">
  <img src="assets/previews/lymma-iphone/lymma-tour.jpg" width="100%" alt="A message from Mochi, the training calendar, a pan-seared salmon recipe and the Social feed">
</picture>

<p align="center">
  <sub><a href="assets/previews/lymma-iphone/lymma-mochi-home.png">Workout</a> ·
  <a href="assets/previews/lymma-iphone/lymma-mochi-read.png">Message</a> ·
  <a href="assets/previews/lymma-iphone/lymma-mochi-chat.png">Chat</a> ·
  <a href="assets/previews/lymma-iphone/lymma-mochi-schedule.png">Reminders</a> ·
  <a href="assets/previews/lymma-iphone/lymma-sport-calendar.png">Calendar</a> ·
  <a href="assets/previews/lymma-iphone/lymma-v3-health.jpg">Health</a> ·
  <a href="assets/previews/lymma-iphone/lymma-food-recipe.png">Recipe</a> ·
  <a href="assets/previews/lymma-iphone/lymma-v3-social.jpg">Social</a></sub>
</p>

**Log your first set.** Sign in, open Health → Workout details and enter a set of bodyweight squats. Check the count and save it. Find it again under Social → Profile → Training history. The high-knees counting demo is preview only.

## Apple Watch

Choose strength training to see the current set and rep. Finish a set and a ring around the display counts down your rest. On a run, glance at your distance, pace and progress toward your goal.

<picture>
  <source media="(max-width: 640px)" srcset="assets/previews/lymma-watch/lymma-watch-tour-compact.jpg">
  <img src="assets/previews/lymma-watch/lymma-watch-tour.jpg" width="100%" alt="Apple Watch workout selection, ready screen, a 42-second rest countdown and running progress">
</picture>

<p align="center">
  <sub><a href="assets/previews/lymma-watch/lymma-watch-start.png">Start</a> ·
  <a href="assets/previews/lymma-watch/lymma-watch-ready.png">Ready</a> ·
  <a href="assets/previews/lymma-watch/lymma-watch-lift.png">Reps</a> ·
  <a href="assets/previews/lymma-watch/lymma-watch-rest.png">Rest</a> ·
  <a href="assets/previews/lymma-watch/lymma-watch-run.png">Run</a></sub>
</p>

The watch previews use SwiftUI views with sample readings. You can review your history on the watch. Saving to Apple Health requires permission, and transfers to iPhone may be queued.

<details>
<summary>Archive · Earlier five-tab iPhone interface and walkthrough</summary>

[▶ 29-second demo](assets/media/lymma-iphone-interactions.mp4) · [Light overview](assets/previews/lymma-iphone/lymma-overview-light.jpg) · [Dark overview](assets/previews/lymma-iphone/lymma-overview-dark.jpg)

- **Overview**　[Home](assets/previews/lymma-iphone/lymma-home-light.png) · [Training](assets/previews/lymma-iphone/lymma-library.png) · [Meals](assets/previews/lymma-iphone/lymma-nutrition.png) · [Community](assets/previews/lymma-iphone/lymma-community.png) · [Profile](assets/previews/lymma-iphone/lymma-profile.png)
- **Training**　[Cardio](assets/previews/lymma-iphone/lymma-cardio.png) · [Workout planner](assets/previews/lymma-iphone/lymma-library-end.png) · [Rep counter](assets/previews/lymma-iphone/lymma-camera.png) · [Rep review](assets/previews/lymma-iphone/lymma-review.png)
- **Meals**　[Hydration plan](assets/previews/lymma-iphone/lymma-water-schedule.png) · [Meal log](assets/previews/lymma-iphone/lymma-food-photo.png) · [Meal review](assets/previews/lymma-iphone/lymma-food-review.png) · [Recipes](assets/previews/lymma-iphone/lymma-food-library.png) · [Recipe details](assets/previews/lymma-iphone/lymma-food-recipe.png) · [Weekly menu](assets/previews/lymma-iphone/lymma-food-plan.png) · [Shopping list](assets/previews/lymma-iphone/lymma-food-basket.png)
- **Community**　[Training story](assets/previews/lymma-iphone/lymma-post.png) · [First 5K](assets/previews/lymma-iphone/lymma-post-run.png) · [Following](assets/previews/lymma-iphone/lymma-friends.png) · [Group run](assets/previews/lymma-iphone/lymma-friends-story.png) · [Circles](assets/previews/lymma-iphone/lymma-circles.png) · [Sprint group](assets/previews/lymma-iphone/lymma-circle-feed.png)
- **Profile**　[Badge collection](assets/previews/lymma-iphone/lymma-badges.png) · [Badge details](assets/previews/lymma-iphone/lymma-badge.png)
- **Settings**　[Overview](assets/previews/lymma-iphone/lymma-settings.png) · [Appearance](assets/previews/lymma-iphone/lymma-appearance.png) · [General](assets/previews/lymma-iphone/lymma-settings-general.png) · [Training](assets/previews/lymma-iphone/lymma-settings-training.png) · [Meals](assets/previews/lymma-iphone/lymma-settings-meals.png) · [Community](assets/previews/lymma-iphone/lymma-settings-community.png) · [Privacy](assets/previews/lymma-iphone/lymma-settings-privacy.png) · [About Lymma](assets/previews/lymma-iphone/lymma-settings-about.png)

</details>

## Quick start

With Xcode and Swift 6 on macOS, open the project from the repository root. The apps use local Swift packages. No model server or Docker setup is needed for the on-device demo.

```sh
open apps/lymma.xcodeproj
```

For a first install, create the ignored file `apps/Config/Local.xcconfig`. Replace the sample values with your [signing team and a unique bundle ID](apps/README.md). Keep both values when updating an existing install.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
LYMMA_BUNDLE_ID = org.example.lymma.demo
```

| Device | Xcode scheme |
| --- | --- |
| [iPhone](apps/ios/README.md) · iOS 18+ | `lymma` |
| [Apple Watch](apps/watchos/README.md) · watchOS 11+ | `lymma-watch` |

Run the iPhone scheme on a connected device, then the watch scheme on its paired Apple Watch. Press <kbd>⌘R</kbd> to run or <kbd>⌘U</kbd> to test.

Run `make check` with Git, Make and Python 3.9+. The optional services expose operational checks only. See the [sample environment](docker/.env.example) for local ports.

## Repository guide

| Directory | What to look for |
| --- | --- |
| [`apps/`](apps/README.md) | iPhone app, Apple Watch app and MotionKit |
| [`packages/training-core/`](packages/training-core/README.md) | Shared workout rules and tests |
| `services/` · [`docker/`](docker/README.md) | Optional Python services and Docker setup for health checks |
| [`docs/`](docs/README.md) · [`assets/`](assets/README.md) | Architecture, device tests and project assets |

Lymma was built from scratch during BayHack. The team’s [original code](LICENSE) and [original artwork](assets/LICENSE) are both licensed under MIT.

[Development history](assets/media/README.md#开发记录) · [Data, models, licenses and AI tools](THIRD_PARTY_NOTICES.md) · [Project cover](cover.jpg)

## Contributing

Both apps use SwiftUI. [TrainingCore](packages/training-core/README.md) is a local Swift package that handles grouping rules and revisions to training records.

To [report a problem](CONTRIBUTING.md), include your device, steps to reproduce the issue and what you expected to happen. Use sample data in screenshots.

<details>
<summary>Developer guides in Simplified Chinese</summary>

- [Xcode setup](apps/README.md) · [Devices and signing](docs/apple-platforms.md) · [Product overview](docs/product.md) · [Roadmap](docs/production/README.md)
- [Architecture](docs/architecture.md) · [Technology choices](docs/tech-stack.md) · [Repository map](docs/README.md)
- [CI/CD](ci/README.md) · [Device tests](docs/verification.md)
- [Assets](assets/README.md) · [Badges](assets/badges/README.md) · [Contribution guide](CONTRIBUTING.md)

</details>
