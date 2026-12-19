<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../assets/lymma-logo-horizontal-dark.svg">
    <img src="../../assets/lymma-logo-horizontal.svg" width="236" alt="Lymma">
  </picture>
</h1>

<p align="center"><strong>今日のトレーニングと、運動後の食事をまとめて計画。</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <strong>日本語</strong> ·
  <a href="README.ko.md">한국어</a> ·
  <a href="README.es.md">Español</a>
</p>

<picture>
  <source media="(max-width: 640px) and (prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-dark.jpg">
  <source media="(max-width: 640px)" srcset="../../assets/previews/lymma-iphone/lymma-overview-compact-light.jpg">
  <source media="(prefers-color-scheme: dark)" srcset="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">
  <img src="../../assets/previews/lymma-iphone/lymma-overview-light.jpg" width="100%" alt="Lymma のアバター用スペース、今日の記録、種目一覧、食事、コミュニティ、バッジの画面">
</picture>

<p align="center">
  <a href="../../assets/previews/lymma-iphone/lymma-home-light.png">ホーム</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-library.png">運動</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-nutrition.png">食事</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-community.png">コミュニティ</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-profile.png">マイページ</a> ·
  <a href="../../assets/previews/lymma-iphone/lymma-overview-dark.jpg">ダークモード</a>
</p>

<p align="center"><sub>iPhone シミュレータで撮影した簡体字中国語の画面です。記録はサンプルで、アプリ内の写真は AI 生成です。 <a href="../../assets/media/lymma-iphone-interactions.mp4">29 秒の操作動画</a></sub></p>

## iPhone で試す

**1 週間のメニューを組む**

週に何日運動するかを決め、縄跳びとダンベルカールをプランに追加します。[回数カウント](../../assets/previews/lymma-iphone/lymma-camera.png)はシミュレーションです。回数を確認・修正したあと、記録に対応している種目だけ端末に保存できます。

**2 人分の夕食を用意する**

24 品のレシピからサーモンのソテーを選び、夕食を 2 人分にすると、[買い物リスト](../../assets/previews/lymma-iphone/lymma-food-basket.png)にサーモン 300 g が加わります。摂取量に反映されるのは、食事の記録を確定したときです。

**みんなの練習をのぞく**

[初めて 5 km を歩かずに走り切った話](../../assets/previews/lymma-iphone/lymma-post-run.png)を読んだり、クライミングのサークルやマイページの[バッジ一覧](../../assets/previews/lymma-iphone/lymma-badges.png)を見たりできます。食事の記録や交流の内容は今回の起動中だけ残り、投稿は外部に公開されません。

## Apple Watch で時間を計る

<img align="right" src="../../assets/previews/lymma-watch-timer.png" width="112" alt="Apple Watch シミュレータで計測中のタイマーと一時停止・終了ボタン">

手元で計測を始め、休憩中は一時停止し、次のセットで再開できます。終了を確定するとタイマーはリセットされます。

現在はフォアグラウンドでの計時に対応しています。心拍数の計測、ヘルスケアへの書き込み、iPhone との同期は未実装です。

<br clear="right">

## ローカルで実行する

Swift 6 対応の Xcode でプロジェクトを開きます。シミュレータでは署名チームの設定やバックエンドの起動は不要です。

```sh
open apps/lymma.xcodeproj
```

`lymma` には iPhone シミュレータ（iOS 18 以降）、`lymma-watch` には Apple Watch シミュレータ（watchOS 11 以降）を選びます。⌘R で実行、⌘U でテストします。リポジトリのルートで `make check` を実行するとプロジェクトを検査できます。

[セットアップ](../../apps/README.md) · [iPhone 操作ガイド](../../apps/ios/README.md) · [Apple Watch 操作ガイド](../../apps/watchos/README.md) · [製品概要](../product.md)

<details>
<summary>開発ドキュメント（簡体字中国語）</summary>

- [デザインガイド](../../DESIGN.md) · [システム設計](../architecture.md) · [技術選定](../tech-stack.md) · [リポジトリ構成](../README.md)
- [無料アカウントと Apple SDK](../apple-platforms.md) · [回数の集計と同期](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [実機での検証](../verification.md) · [素材一覧](../../assets/README.md) · [バッジ](../../assets/badges/README.md) · [貢献ガイド](../../CONTRIBUTING.md)

</details>
