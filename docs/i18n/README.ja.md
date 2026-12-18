<h1 align="center">Lymma</h1>

<p align="center"><strong>iPhone で回数を数え、Apple Watch でトレーニング全体を記録。</strong></p>

<p align="center">
  <a href="../../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <strong>日本語</strong> ·
  <a href="README.ko.md">한국어</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="../product.md">製品概要</a> ·
  <a href="../../apps/ios/README.md">iPhone</a> ·
  <a href="../../apps/watchos/README.md">Apple Watch</a> ·
  <a href="../architecture.md">設計</a> ·
  <a href="../../ci/README.md">CI/CD</a> ·
  <a href="../README.md">ドキュメント</a>
</p>

![iPhone でサイドレイズの回数と3種目の記録を表示し、Apple Watch で経過時間と心拍数を確認。](../../assets/previews/training-preview.svg)

<p align="center"><sub>画面イメージ（簡体字中国語） · 数値は例です</sub></p>

## 複数の種目を組み合わせる

**種目を選択。** ダンベルベンチプレスとアームカールをプランに追加します。有酸素運動から縄跳びやジャンピングジャックも選べます。

**ワンハンドローをプレビュー。** 6回目のあとに別の人が映ると、デモのカウントが止まります。再開して7回目を終えます。

**回数を確認。** 必要なら回数を修正します。プレビューの内容は履歴に残りません。

## 主な機能

| トレーニング中 | トレーニング後 |
| --- | --- |
| **[運動の記録](../modules/recording.md)** · 手元で経過時間と心拍数を確認し、iPhone で1日の活動量を振り返れます。 | **[トレーニング履歴](../modules/planning.md)** · 部位別に週のセット数を確認し、前回のメニューを再利用できます。 |
| **[フォームの確認](../modules/coach.md)** · カメラの位置を調整し、動作の回数を確認できます。鍛える部位は選んだ種目から推定します。 | **[アバターとチーム](../modules/community.md)** · アバターを着せ替え、共有する内容と相手を選べます。 |
| **[手入力](../../apps/ios/README.md)** · Apple Watch がなくても、カメラや通信が使えなくてもセットを記録できます。 | **[献立とレシピ](../modules/nutrition.md)** · 食材や食事制限に合わせてレシピを絞り込み、人数分の買い物リストを作れます。 |
| **[器具と重量](../modules/equipment.md)** · ダンベル種目を選び、重量と単位を確認してからセットを記録します。 | **[今日のまとめ](../modules/body-model.md)** · 運動と食事の記録を振り返り、時間帯に合うレシピを選べます。 |

## データの保存先

トレーニング映像は iPhone 内で処理し、本人が確定した回数を端末に保存します。[任意の画像認識](../../services/inference/README.md)では、その都度選択して送信に同意した写真だけが送られます。Apple Watch はトレーニングを Apple の「ヘルスケア」に記録します。[個人用バックアップ](../../services/sync/README.md) は初期設定ではオフです。初版の対象は、対応種目のうち本人が確定したセットの概要だけです。チームへの共有は別途確認します。

## 開発ガイド

**対象 OS** · iOS 18 以降、watchOS 11 以降<br>
**開発環境** · Xcode、Swift、SwiftUI

以下の詳細資料は簡体字中国語で記載しています。

- [デザインガイド](../../DESIGN.md) · [システム設計](../architecture.md) · [技術選定](../tech-stack.md) · [リポジトリ構成](../README.md)
- [無料アカウントと Apple SDK](../apple-platforms.md) · [回数の集計と同期](../../packages/training-core/README.md)
- [CI/CD](../../ci/README.md) · [実機での検証](../verification.md) · [素材一覧](../../assets/README.md) · [バッジ](../../assets/badges/README.md) · [貢献ガイド](../../CONTRIBUTING.md)
