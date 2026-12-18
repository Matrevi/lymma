<h1 align="center">luckystar</h1>

<p align="center"><strong>iPhone으로 횟수를 세고 Apple Watch로 운동 전체를 기록하세요.</strong></p>

<p align="center">
  <a href="../apple-platforms.md"><img src="../../assets/badge-ios.svg" alt="iOS 17+" height="22"></a>
  <a href="../apple-platforms.md"><img src="../../assets/badge-watchos.svg" alt="watchOS 10+" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-swiftui.svg" alt="UI SwiftUI" height="22"></a>
  <a href="../tech-stack.md"><img src="../../assets/badge-xcode.svg" alt="IDE Xcode" height="22"></a>
</p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja.md">日本語</a> ·
  <strong>한국어</strong> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="../product.md">제품 소개</a> ·
  <a href="../../apps/ios/README.md">iPhone</a> ·
  <a href="../../apps/watchos/README.md">Apple Watch</a> ·
  <a href="../architecture.md">아키텍처</a> ·
  <a href="../../ci/README.md">CI/CD</a> ·
  <a href="../README.md">문서</a>
</p>

![스쿼트 화면 예시. iPhone은 6회째를, Apple Watch는 운동 시간과 심박수를 표시합니다. 운동 요약에는 3세트 총 24회가 표시됩니다.](../../assets/training-preview.svg)

<p align="center"><sub>중국어 간체 화면 예시 · 수치는 설명을 위한 예시입니다</sub></p>

## 첫 스쿼트부터 마지막 세트까지

**iPhone을 옆에 세워 두세요.** 전면 또는 후면 카메라를 선택하고 고관절과 무릎, 발목이 화면에 들어오도록 카메라에 옆모습을 보여 주세요. Apple Watch는 전체 운동 시간을 재고 iPhone은 세트별 횟수를 셉니다.

**6회째에 다른 사람이 지나가면 어떻게 될까요?** 화면에 두 번째 사람이 잡히면 6회에서 멈춥니다. 다시 똑바로 서면 이어서 셉니다. 중간에 끊긴 두 동작을 합쳐 한 번으로 세는 일을 막을 수 있습니다.

**화면에는 7회, 실제로는 8회.** 세트를 저장하기 전에 8회로 고칠 수 있습니다. 8회씩 3세트를 마치면 총 24회로 기록됩니다. 운동한 부위를 선택하면 해당 부위에 포함된 운동과 세트를 확인할 수 있습니다.

## 주요 기능

| 운동 중 | 운동 후 |
| --- | --- |
| **[운동 기록](../modules/recording.md)** · 손목에서 운동 시간과 심박수를 확인하고 iPhone에서 하루 활동량을 살펴보세요. | **[운동 돌아보기](../modules/planning.md)** · 부위별 주간 세트 수를 확인하고 이전 운동 계획을 다시 사용하세요. |
| **[자세 안내](../modules/coach.md)** · 카메라 위치와 반복 횟수를 확인하세요. 운동 부위는 선택한 종목에 따라 추정합니다. | **[아바타와 팀](../modules/community.md)** · 아바타를 꾸미고 누구와 어떤 내용을 공유할지 정하세요. |
| **[직접 입력](../../apps/ios/README.md)** · Apple Watch나 카메라 권한, 인터넷 연결 없이도 세트를 기록할 수 있습니다. | **[식단과 레시피](../modules/nutrition.md)** · 재료와 식이 제한에 맞춰 레시피를 고르고 인분에 맞게 장보기 목록을 합치세요. |
| **[기구와 중량](../modules/equipment.md)** · 덤벨 운동을 선택하고 중량과 단위를 확인한 후 세트를 기록하세요. | **[오늘의 기록](../modules/body-model.md)** · 운동과 식사 기록을 보고 시간대에 맞는 레시피를 골라 보세요. |

## 데이터 저장 위치

운동 영상은 iPhone 안에서 처리하며, 직접 확인한 횟수도 iPhone에 저장합니다. [선택형 이미지 인식](../../services/inference/README.md)을 사용할 때에는 매번 직접 선택하고 전송에 동의한 사진만 보냅니다. Apple Watch는 운동 기록을 Apple 건강 앱에 저장합니다. [개인 백업](../../services/sync/README.md)은 기본적으로 꺼져 있습니다. 첫 버전에서는 직접 확정한 맨몸 스쿼트 세트 요약만 백업할 수 있습니다. 팀에 공유하려면 별도로 확인해야 합니다.

## 개발 가이드

**대상 운영체제** · iOS 17 이상, watchOS 10 이상<br>
**개발 환경** · Xcode, Swift, SwiftUI

아래 상세 문서는 중국어 간체로 작성되어 있습니다.

- [디자인 가이드](../../DESIGN.md) · [시스템 구조](../architecture.md) · [기술 선정 기준](../tech-stack.md) · [저장소 구성](../README.md)
- [무료 Apple 계정과 SDK](../apple-platforms.md) · [횟수 집계 및 동기화 규칙](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [실기기 테스트](../verification.md) · [자료 목록](../../assets/README.md)

[Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account)의 프로비저닝 프로파일은 발급 후 7일이 지나면 만료됩니다. 시연 전에 두 기기에서 앱이 실행되는지 확인하세요.
