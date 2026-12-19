<p align="center">
  <sub><strong>English</strong> ·
  <a href="docs/i18n/README.zh-CN.md">简体中文</a> ·
  <a href="docs/i18n/README.ja.md">日本語</a> ·
  <a href="docs/i18n/README.ko.md">한국어</a> ·
  <a href="docs/i18n/README.es.md">Español</a></sub>
</p>

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lymma-logo-horizontal-dark.svg">
    <img src="assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>Plan workouts and meals on iPhone. Time each set on Apple Watch.</strong></p>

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
  <a href="assets/media/lymma-iphone-interactions.mp4"><strong>▶ 29-second demo</strong></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="DESIGN.md">Design guide</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-hero-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="assets/previews/lymma-iphone/lymma-hero-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="assets/previews/lymma-iphone/lymma-hero-dark.jpg">
  <img src="assets/previews/lymma-iphone/lymma-hero-light.jpg" width="100%" alt="Lymma on iPhone with Home in the center, flanked by Training, Community, Meals and Profile">
</picture>

<p align="center">
  <sub>iPhone simulator · Simplified Chinese UI · Sample data and AI-generated photos<br><a href="assets/previews/lymma-iphone/lymma-overview-light.jpg">Light mode</a> / <a href="assets/previews/lymma-iphone/lymma-overview-dark.jpg">Dark mode</a></sub>
</p>

<details>
<summary>Explore all iPhone screens</summary>

- **Overview**　[Home](assets/previews/lymma-iphone/lymma-home-light.png) · [Training](assets/previews/lymma-iphone/lymma-library.png) · [Meals](assets/previews/lymma-iphone/lymma-nutrition.png) · [Community](assets/previews/lymma-iphone/lymma-community.png) · [Profile](assets/previews/lymma-iphone/lymma-profile.png)
- **Training**　[Cardio](assets/previews/lymma-iphone/lymma-cardio.png) · [Workout planner](assets/previews/lymma-iphone/lymma-library-end.png) · [Rep counter](assets/previews/lymma-iphone/lymma-camera.png) · [Rep review](assets/previews/lymma-iphone/lymma-review.png)
- **Meals**　[Hydration plan](assets/previews/lymma-iphone/lymma-water-schedule.png) · [Meal log](assets/previews/lymma-iphone/lymma-food-photo.png) · [Meal review](assets/previews/lymma-iphone/lymma-food-review.png) · [Recipes](assets/previews/lymma-iphone/lymma-food-library.png) · [Recipe details](assets/previews/lymma-iphone/lymma-food-recipe.png) · [Weekly menu](assets/previews/lymma-iphone/lymma-food-plan.png) · [Shopping list](assets/previews/lymma-iphone/lymma-food-basket.png)
- **Community**　[Training story](assets/previews/lymma-iphone/lymma-post.png) · [First 5K](assets/previews/lymma-iphone/lymma-post-run.png) · [Following](assets/previews/lymma-iphone/lymma-friends.png) · [Group run](assets/previews/lymma-iphone/lymma-friends-story.png) · [Circles](assets/previews/lymma-iphone/lymma-circles.png) · [Sprint group](assets/previews/lymma-iphone/lymma-circle-feed.png)
- **Profile**　[Badge collection](assets/previews/lymma-iphone/lymma-badges.png) · [Badge details](assets/previews/lymma-iphone/lymma-badge.png)
- **Settings**　[Overview](assets/previews/lymma-iphone/lymma-settings.png) · [Appearance](assets/previews/lymma-iphone/lymma-appearance.png) · [General](assets/previews/lymma-iphone/lymma-settings-general.png) · [Training](assets/previews/lymma-iphone/lymma-settings-training.png) · [Meals](assets/previews/lymma-iphone/lymma-settings-meals.png) · [Community](assets/previews/lymma-iphone/lymma-settings-community.png) · [Privacy](assets/previews/lymma-iphone/lymma-settings-privacy.png) · [About Lymma](assets/previews/lymma-iphone/lymma-settings-about.png)

</details>

## Your first workout

<img align="right" src="assets/previews/lymma-watch-timer.png" width="112" alt="The running timer with pause and end controls in the Apple Watch simulator">

**Plan the week.** Open Weekly Plan in [Training](assets/previews/lymma-iphone/lymma-library.png) to set your weekly goal. Add jump rope and bodyweight squats, then check today’s plan on the [home screen](assets/previews/lymma-iphone/lymma-home-light.png).

**Time a set.** Start the timer on Apple Watch, pause between sets and resume when you’re ready. Confirming the end resets the timer.

**Log your reps.** Enter a set of bodyweight squats by hand, confirm the count and save it on your iPhone. For high knees, you can try the [simulated counter](assets/previews/lymma-iphone/lymma-camera.png) and [review the count](assets/previews/lymma-iphone/lymma-review.png) without adding a log entry.

> The watch timer runs in the foreground. Heart rate, Apple Health and iPhone sync aren’t available yet.

## After training

**Dinner for two.** Pick [pan-seared salmon](assets/previews/lymma-iphone/lymma-food-recipe.png) from 24 recipes. Set dinner to two servings and the [shopping list](assets/previews/lymma-iphone/lymma-food-basket.png) calls for 300 g of salmon. Your [daily intake](assets/previews/lymma-iphone/lymma-nutrition.png) changes only when you confirm the meal.

**A first 5K.** Read [one runner’s account of their first nonstop 5K](assets/previews/lymma-iphone/lymma-post-run.png) in the [community feed](assets/previews/lymma-iphone/lymma-community.png). Visit a climbing circle or open the [badge collection](assets/previews/lymma-iphone/lymma-badges.png) in [Profile](assets/previews/lymma-iphone/lymma-profile.png).

> Meal records and community activity last for one session. Posts stay on your device.

## Quick start

Open the project from the repository root in Xcode with Swift 6. The simulators work without a signing team, Docker or a backend.

```sh
open apps/lymma.xcodeproj
```

| Simulator | Xcode scheme |
| --- | --- |
| [iPhone](apps/ios/README.md) · iOS 18+ | `lymma` |
| [Apple Watch](apps/watchos/README.md) · watchOS 11+ | `lymma-watch` |

Select a scheme and simulator, then press <kbd>⌘R</kbd> to run or <kbd>⌘U</kbd> to test. Run `make check` to verify the repository.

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
