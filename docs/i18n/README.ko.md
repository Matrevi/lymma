<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>오늘의 운동과 운동 후 식사를 함께 계획해 보세요.</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja.md">日本語</a> ·
  <strong>한국어</strong> ·
  <a href="README.es.md">Español</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-overview-light.jpg" width="100%" alt="Lymma의 아바타 공간, 오늘의 활동 요약, 운동 목록, 식단, 커뮤니티와 배지 화면">
</picture>

<p align="center">
  <a href="../../assets/previews/lymma-iphone/lymma-home-light.png">홈</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-library.png">운동</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-nutrition.png">식단</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-community.png">커뮤니티</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-profile.png">프로필</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">다크 모드</a>
</p>

<p align="center"><sub>iPhone 시뮬레이터에서 촬영한 중국어 간체 화면입니다. 기록은 예시 데이터이며 앱 안의 사진은 AI로 생성했습니다. <a href="../../assets/media/lymma-iphone-interactions.mp4">29초 시연 영상</a></sub></p>

## iPhone에서 둘러보기

**일주일 운동 계획 세우기**

주간 운동 일수를 정하고 줄넘기와 덤벨 컬을 계획에 추가하세요. [횟수 측정](../../assets/previews/lymma-iphone/lymma-camera.png)은 시뮬레이션으로 진행됩니다. 횟수를 확인하고 수정한 뒤 기록 기능을 지원하는 종목만 기기에 저장할 수 있습니다.

**두 사람의 저녁 준비하기**

레시피 24개 중 연어구이를 골라 저녁 식사를 2인분으로 설정하면 [장보기 목록](../../assets/previews/lymma-iphone/lymma-food-basket.png)에 연어 300g이 추가됩니다. 식사 기록을 확정해야 하루 섭취량에 반영됩니다.

**다른 사람의 운동 이야기 읽기**

[처음으로 쉬지 않고 5km를 달린 이야기](../../assets/previews/lymma-iphone/lymma-post-run.png)를 읽고 클라이밍 모임에 들러 보세요. 프로필에서는 [배지 모음](../../assets/previews/lymma-iphone/lymma-badges.png)을 볼 수 있습니다. 식사 기록과 커뮤니티 활동은 앱을 재시작하면 초기화되며 게시물은 온라인에 공개되지 않습니다.

## Apple Watch로 운동 시간 재기

<img align="right" src="../../assets/previews/lymma-watch-timer.png" width="112" alt="Apple Watch 시뮬레이터에 표시된 운동 시간과 일시 정지 및 종료 버튼">

손목에서 타이머를 시작하고 쉬는 동안 잠시 멈췄다가 다음 세트에 다시 시작하세요. 종료를 확인하면 타이머가 초기화됩니다.

현재 타이머는 포그라운드에서 작동합니다. 심박수 측정, Apple 건강 앱 연동과 iPhone 동기화는 아직 지원하지 않습니다.

<br clear="right">

## 로컬에서 실행하기

Swift 6를 지원하는 Xcode에서 프로젝트를 엽니다. 시뮬레이터에서는 서명 팀을 설정하거나 백엔드를 실행할 필요가 없습니다.

```sh
open apps/lymma.xcodeproj
```

`lymma`는 iPhone 시뮬레이터(iOS 18 이상), `lymma-watch`는 Apple Watch 시뮬레이터(watchOS 11 이상)를 선택합니다. ⌘R로 실행하고 ⌘U로 테스트합니다. 저장소 루트에서 `make check`로 프로젝트를 검사할 수 있습니다.

[실행 방법](../../apps/README.md) · [iPhone 사용법](../../apps/ios/README.md) · [Apple Watch 사용법](../../apps/watchos/README.md) · [제품 소개](../product.md)

<details>
<summary>개발 문서(중국어 간체)</summary>

- [디자인 가이드](../../DESIGN.md) · [시스템 구조](../architecture.md) · [기술 선정 기준](../tech-stack.md) · [저장소 구성](../README.md)
- [무료 Apple 계정과 SDK](../apple-platforms.md) · [횟수 집계 및 동기화 규칙](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [실기기 테스트](../verification.md) · [자료 목록](../../assets/README.md) · [배지](../../assets/badges/README.md) · [기여 가이드](../../CONTRIBUTING.md)

</details>
