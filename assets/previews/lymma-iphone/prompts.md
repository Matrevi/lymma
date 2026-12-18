# Lymma · iPhone 视觉交接

[首页浅深色概念稿](lymma-home-overview.png)由 OpenAI ImageGen 基于前一版首页生成。右列刻意留空。概念稿使用合成进度，实际周环由日记决定。系统玻璃、字号与布局见[离线评审页](index.html)中的 SwiftUI 截图。运动与社群源图见[摄影素材与完整提示词](photography.md)。

## 首页调整提示词

```text
精准微调附图中两台 iPhone 的 Lymma 首页，保留左右并排的浅色、深色原图、整张界面比例、黑白暖黄色、字体样式和所有留白。两台手机完全同步，只进行以下两个局部更改。1. 在每台手机的 Lymma 斜体字标同一行最右边，彻底移除圆形历史图标、玻璃按钮及阴影，原位置改为右对齐纯文字「12月18日 周五」，中文系统字体，单行、中等字号和字重，比 Lymma 小，浅色版黑字深色版白字。没有日历图标、没有边框、不带胶囊，不改上面系统状态栏。2. 在每台手机左侧小天气卡内部，改成左右横向两部分并整体居中。左半边单独一个醒目温暖的金色太阳 SF Symbol，垂直居中。右半边是两行数字与文字，第一行醒目「18°」，第二行较小的「晴」，两行居中对齐。太阳与右侧文字组左右并排，不能把太阳放在数字上面。不加标题、箭头、提醒或其他文字。天气卡外框和下方的「今日计划」卡保持大小与位置。中部最右边仍然必须是横跨天气与计划两行的一个完整纯白（深色模式深灰）空卡片，无图无字。其余元素保持原样，通栏「今日消耗」67% 黄环和 335/500 大卡，黄色「开始训练」按钮，下部通栏「本周进度」环及系统玻璃底栏「首页、运动、社群、我的」。只输出两张并排手机界面，完整无裁切。
```

## iPhone 操作层 · Liquid Glass

[浅深色参考稿](lymma-glass-design.png)。ImageGen 生成，供实现前对照。运行时的标签栏、分段控件、符号和日期采用系统实际效果。

四屏横向排列，首页和运动各一对浅深色，按手持 35 厘米观察 iPhone 17 Pro Max。暖白、炭黑、日光黄，原生玻璃只承载操作。首页右上显示 12月18日 周五，67% 刻度环和 335/500 大卡在同一墨黑面上，调节键悬浮。左侧晴天 18° 和腿部训练，右列留空，黄色开始训练按钮。下方 0/3 天与三分化 · 腿部。运动页顶端周计划，搜索下方相机计次与手动记录共享玻璃操作面，动作库用跳绳、弯举、卧推、卷腹、划船等黑白缩略图，计划车悬浮于四项原生标签栏之上。读数与正文不折射，避免额外说明、装饰和遮挡。

## 社群训练分享

[浅深色列表与帖子详情](lymma-community-design.png)由 ImageGen 在编码前生成，用于对照内容比例与阅读顺序。真实列表使用原生分段选择器与系统导航，作者使用项目头像。帖子摄影见[素材说明](photography.md)。

```text
Create a polished, realistic native iPhone app design sheet for Chinese sports journaling app Lymma. A wide landscape image with FOUR full height iPhone 17 Pro Max app screens side-by-side, perfectly aligned, no mockup device frames, no outside headings, no captions, no marketing, no cut-off bottom. For handheld viewing 35 cm. Screenshot 1 = fitness SOCIAL COMMUNITY masonry feed in LIGHT mode, screenshot 2 = the exact SAME feed in DARK, screenshot 3 = POST DETAIL in LIGHT and screenshot 4 = that exact post detail in DARK. Native SwiftUI visual style. Warm white to pale grey background with white surfaces, black and graphite dark mode, clear PingFang SC Simplified Chinese, understated system SF Symbols. Apple real Liquid Glass navigation chrome; no glass on normal cards, black type, only sparing sunshine yellow and amber on selected controls. Authentic lifestyle sports photography dominates.
FEED: compact header large bold “社群” on the left, on the right two icons in native joined liquid clear glass pill, outline bookmark then +. Under it one native segmented control "小队  发现" with 小队 selected. Immediately under, two equal-width columns tightly packed like a photo journal, distinctly uneven masonry: 8pt narrow gap, NOT aligned rows. Solid white or dark charcoal cards with subtle 14pt round corners and no heavy borders/shadows. Top left horizontal 3:2 warm sunlight and a black dumbbell on a wooden gym floor beside a yellow rolled mat; below photo, left aligned short black title “窗边的一平米健身房”, then one compact row with small circle whimsical athlete profile picture + “阿南” on left, an outline heart with 12 on right. Top right is a tall 4:5 sunrise photo, an adult woman running away along a waterfront promenade with skyline, pale morning peach sky, orange running top and black shorts; title “第一次不停下来跑完 5 公里”, avatar and “小禾” and like count 86. Left second card starts EARLIER than right second: tall colorful boulder climbing indoor wall and an adult climber, title “终于摸到最后一块岩点”. Right second card: blue swimming pool with lane ropes and swimmer title “下班后，游了 800 米”. Below, partial photo of road cycling and a bright core exercise studio. No stickers, hashtags, extra comments, dates or overlays on cards. Show 4-6 different cards. Bottom floating native iOS Liquid Glass tab bar “首页 运动 社群 我的”, third selected with warm honey amber. Content scrolls behind.
DETAIL both right screens: iOS system nav back chevron glass circle on left, small round avatar and name “阿南” and ellipsis menu top right. Single large WIDE photo, exactly the same yellow mat and black dumbbell from the first card, with warm golden light through windows. Below, editorial bold headline “窗边的一平米健身房”. Two or three readable Chinese body paragraphs: “早上把茶几往旁边挪了一点，正好铺开一张垫子。” “今天练了单臂划船和弯举，最后一组换了轻一点的重量，动作反而更稳了。” “你们在家都在哪儿练？” Under a hairline, '评论 3' and two sample one-line chat replies with different tiny avatars. Bottom anchored single glass action bar with pencil icon “写评论”, outline heart 12, comment icon 3, bookmark. No tab bar in detail. Real product. Matching posts and data on both variants. Neat hand-spaced text, clear hierarchy.
```

## 好友与社区

[好友与社区的浅深色效果图](lymma-friends-community-design.png)参考上一版 iPhone 17e 的两张社群截图，分别展示两个分区。图片与标题的组合用于确定方向。实际互关头像、赞数和文字以[模拟器截图](index.html)为准。

```text
Create a single polished LANDSCAPE 2:1 four-panel iOS design comparison using the two attached Lymma SwiftUI screenshots as the exact foundation. Four narrow complete phone screens left to right, at equal scale, no extra padding, no phone frames, no labels outside UI, all safe areas and bottom native tab bars visible. Preserve the quiet native typography, white or true black theme, photography, 2-column staggered masonry with different image aspect ratios, little round illustrated author avatars, readable Chinese titles and outline heart counts under images. The top main title is always “社群”. Keep the simple joined glass control with bookmark and plus. IMPORTANT, every screen now has an iOS segmented selector with exactly TWO labels: left is “好友” and right is “社区”. NO “小队” and NO “发现”. On panels 1 and 2 select the LEFT “好友” segment, panels 3 and 4 select the RIGHT “社区” segment. Underline nothing. Bottom native glass tab bar “首页 运动 社群 我的” with 社群 active. Material over controls only. No social graph labels, algorithm explanations, chips, category rows, hashtags, ads or extra text.
Panels 1 and 2 are an identical pair of FRIENDS feeds (light mode then dark). They should feel lively and close, photos taken by friends. Top LEFT TALL photo of two fully clothed young adult women friends running together away from the camera on a red athletics track beneath apricot twilight; title “边聊边跑，五公里” by 叶子, 8 hearts. Top RIGHT shorter horizontal photo of two red and black table tennis paddles and a white ball against deep blue table in natural warm window light; title “今晚球台见” by 吉米, 6 hearts. Start next RIGHT card immediately underneath, a landscape photo of a small group hiking a green mountain ridge, “翻过山脊，云在脚下”. Next LEFT card under runners is a badminton player mid jump on an indoor court, title “连续对拉 20 拍”. Below, a casual cycle morning with two helmets and two coffees, and outdoor exercise. Keep uneven columns with minimal separation.
Panels 3 and 4 are a matching pair of PUBLIC COMMUNITY feeds, light and dark. Keep all the photos and titles from the reference screenshots: warm studio dumbbell and yellow mat at top left, orange morning river runner top right, brightly colored bouldering and swimming under them. Only replace the segment labels and put the active highlight on the right “社区”. All four phone views match the original app's refined scale, spacing and warmth.
```
