# Lymma · iPhone 视觉交接

## 墨驰的小屋

[清晨和白天的概念双联图](lymma-mochi-room-design.png)展示同一间房的两个时刻。左边在窗下的床上熟睡，右边在运动垫上伸展。手机单屏显示其中一个时刻，点家具可以改变活动，形象选择收在「我的 → 我的形象」。

原画、提示、三套灯光和 Blender 母版见[房间资产交接](../../avatars/mochi/lymma-mochi-room.md)。角色有[独立的透明姿势图](../../avatars/mochi/frames/README.md)，与家具对齐需遵守[小屋交互规格](../../../docs/specs/pf-mochi-room.md)。

## 墨驰 R94 历史对照

[首页浅色](lymma-home-light.png)、[首页深色](lymma-home-dark.png)、[侧面](lymma-mochi-side.png)与[背面](lymma-mochi-back.png)展示从原始 Blender 文件导出的角色。通过手机前端原生渲染，详见[墨驰接入说明](../../../docs/specs/pf-mochi.md)。个人页小窗使用同一角色的正面渲染。通过[选择形象](lymma-characters.png)可以[预览候选头像](lymma-character-preview-dark.png)，复用已有 12 张 256 像素的[角色资源](../../avatars/README.md#社区头像参考)。下方旧概念稿用于对照角色接入前的留白布局。

## 形象区和紧凑指标

[浅深色首页稿](lymma-home-stage-design.png)由内置 ImageGen 根据上一个版本的两张运行截图生成。要求保留小马、日期和原生五项标签，保留全宽空白窗口，增高至略高于正方形，将四行指标整体下移到紧邻原生底栏的位置。火焰与圆体 335/500 大卡下方使用橙黄细刻度，右侧晴天 18°。去掉调节按钮和箭头。今日计划只显示训练方向与启动入口。本周训练用 0/3 天与周一到周日的标记，金圈表示今天。补充蓝色水杯与下次提醒。右上角的粗斜体日号带一笔金色短线，旁边上下排月份和星期。玻璃限于操作。实际外观见[运行截图](index.html)，下文的早期稿件保留用于对照。

## 关注、推荐与圈子

内置 ImageGen 参考上一版社群两种外观，生成[三分区效果稿](lymma-community-circles-design.png)。人物、文字、控件间距以[模拟器截图](index.html)为准。运动员照片另见[摄影原图](photography.md)。

```text
Use case: ui-mockup. Create ONE wide landscape high-fidelity screenshot sheet with FOUR complete iPhone app screens (very tall, no outer device rendering) side by side flush, 4 equal widths, aligned safe areas, 1px seams. Handheld 35 cm. Native Chinese Lymma iOS sports journal. Use attached two real Lymma screenshots as design reference for the first two screens. FULL screens right down to the bottom, no annotations, no meta text. This is an iteration of the actual product, retaining compact system spacing, soft warm white and ink black, amber SF symbols, restrained iPhone Liquid Glass only on controls and one floating tab bar; photographs on solid surfaces. The design task is to add a third top segment to each and design the new circles directory in both light and dark.
Top of ALL four: status bar then immediately ONE ROW: wide native segmented picker on left with three equally wide readable EXACT Simplified Chinese labels “关注” “推荐” “圈子” in that order. No top page title or space for one. Trailing controls on right aligned with that picker. All four use original floating bottom bar four tabs “首页” “运动” “社群” “我的” with “社群” highlighted. No headers repeating the tab name. No gradients or oversize lettering, decorative badges, artificial text, stickers or additional controls.
Screen 1: LIGHT MODE. Select 关注 (first). Right outline bookmark and plus grouped in a compact glass pill. Preserve reference 1 photo-led irregular two-column waterfall, real images of two women jogging on track at sunset, ping pong paddles, hiking and badminton with captions “边聊边跑，五公里” “今晚球台见” and avatar/name/heart.
Screen 2: DARK MODE. Select 推荐 (middle). Right outline bookmark and plus same as second reference. Keep reference 2 waterfall sports training photos and captions: indoor dumbbell and yellow mat, runner at river, bouldering, swimming.
Screen 3 and 4: exactly same new CIRCLES directory in light and dark mode respectively. Top selector last segment 圈子 selected, compact simple native glass filter on the right with only text “已加入” and small double-person symbol in amber. Directly below, left-aligned modest section heading “运动员”. Two beautiful equal athlete tiles side by side: bright square editorial sports photo of fictional East Asian adult male sprinter at an outdoor red track in black and gold training kit on left, fictional East Asian adult woman rock climber smiling at a colorful bouldering gym on right. Two-line-free single caption on a solid strip under each “林澈 · 短跑” and “夏宁 · 攀岩”, thin chevrons. Then left aligned section title “运动圈”. Single native grouped list containing four generous rows, each with a distinct rounded square photo left, one bold readable name and short one-line muted latest story below, right chevron. Row 1 jogging track photo with “城市夜跑” / “边聊边跑，五公里”, row 2 coastline cycling photo with “周末骑行” / “第七个弯，见到海了”, row 3 racket photo with “球拍俱乐部” / “今晚球台见”, row 4 dumbbells image with “居家力量” / “窗边的一平米健身房”. Crisp Chinese. Generous cropping of athletic portraits. Keep same composition and photos in both themes on the two right phones. All four panels should feel like screens from one finished app.
```

### 我的空间与头像

先用 ImageGen 制作[默认封面](../../../apps/ios/Resources/Photography.xcassets/lymma-space-cover.imageset/lymma-space-cover.png)，横幅采用湖边弧形跑道、晨雾与日出，顶部留出导航和状态栏空间。再用封面与已接入角色徽章的两张模拟器截图生成[浅深色空间与头像菜单](lymma-profile-space-design.png)。头像跨越封面下沿，签名置于纯色背景，三个徽章露出名称和星标，主徽章居中。该稿的头像菜单已由全屏头像替代。

### 已自律与全屏头像

以[全屏头像稿](lymma-intensity-avatar-design.png)中的黑底圆图、关闭键与三行操作为参考。保留两处头像入口，均从圆形头像放大进入。早期稿的短周期点阵已改为[全年浅深色设计](lymma-training-year-design.png)。沿用七行紧凑方格、底部月份和右上年份选择，去掉色阶说明。设计图完成后将标题直接在代码中改为「已自律 N 天」。

[浅色](lymma-year.png)与[深色](lymma-year-dark.png)为 SwiftUI 的模拟器截图，使用隔离的 86 天合成记录展示色阶。安装包和个人页的常规截图使用日记实际返回的记录。

### 主页展示选择

[主页展示概念稿](lymma-badge-display-design.png)以接入新版美术后的个人页与图鉴运行图为参考。ImageGen 分别展示浅色个人页、自选排序面板与深色自动展示。第一枚居中，次要两枚稍小并往后收。自动模式按星级优先，手动模式显示添加、移除和原生拖动柄。控制栏使用系统玻璃，列表采用分组实底。应用保留原图星数，最终布局以运行截图为准。

## 首行与页面标题

内置 ImageGen 生成[首行布局对照稿](lymma-first-row-design.png)。输入为 `ae0f55b` 的运动浅色、社群深色、我的浅色与设置深色截图。只参考顶部布局。实际文案、控件与完整菜单以[模拟器截图](index.html)为准。

```text
Use case: ui-mockup. Make ONE wide, landscape four-panel visual comparison of the iPhone app Lymma, replacing redundant headings with a single useful first row on each screen. The four attached Chinese UI screenshots are the exact layout and style references to revise, one for each panel in the original order. Show all four entire vertical UI screenshots flush side by side, matched size, very thin gutter, no outer phones, background or captions. Use the native iPhone screenshot aspect ratio for each phone, handheld distance, current Apple SwiftUI Liquid Glass. Preserve the supplied light first and third and dark second and fourth, Chinese text, fonts, gallery photographs, badges and restrained yellow controls. Respect the system status bar and safe area. Content begins immediately below status bar, NO left-hand page names and NO extra empty header strip. IMPORTANT changes by panel:
1 Light training. Remove top 运动 heading. Move 搜索动作或器械 field up to first row left and place glass calendar 周计划 button on the right end of that SAME row. Then shared 相机计次 and 手动记录 control and original 动作库, filters, photos and cart.
2 Dark social. Delete 社群 title. Place segmented 好友 社区 selector (社区 selected) left on the same top row as the two right glass controls bookmark and plus, with 2-column masonry photo feed beginning directly below it. Keep window dumbbell, jogger and climbing photos.
3 Light profile. Remove 我的 heading. Move up black and white avatar with pencil and 林一 name, gear at far right of that SAME row. Keep the two square panels 我的形象 (empty) 我的徽章 (3 badges), monthly figures and menu.
In each of 1 2 3 keep the corresponding four native glass bottom tab items 首页 运动 社群 我的 with their icons, matching current selection. Tab names appear ONLY at bottom.
4 Dark settings. Replace the large left 设置 title with small centered 设置 on SAME ROW as back chevron. Just below, immediately start the three native grouped lists as shown, 通用 界面与显示, 训练与计次 饮食偏好 社群, 数据与隐私 关于 Lymma. No tab bar here.
No added UI, no banners, explanatory text, oversized titles or watermarks. Keep real Chinese glyphs crisp. Show a finished product.
```

## 首页概念稿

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

## 我的形象与徽章库

[新徽章浅深色概念稿](lymma-achievements-design.png)以[美术总览](../../badges/achievements/README.md)、原图鉴浅色与详情深色截图作为参考。先用 ImageGen 预览，再按[功能规格](../../../docs/specs/pf-profile-showcase.md)实现。早期[个人页构图](lymma-profile-design.png)只用来核对窗口位置。

构图要求为浅色三列徽章库、深色已获得详情和浅色未获得详情。保留马匹角色、金属圆框、底部星标与透明边缘。轻微斜向反光、短投影与薄边表现珐琅质感。彩色在前，灰色在后，锁只标注未获得的条目。大图下方显示状态、名称与条件，进度可缺省。顶部为原生导航，面板由系统提供。

概念稿中的字样、星数和标题锁图标不作为资产。应用直接从 `assets/badges/achievements` 引用 13 张编号原图，以 SwiftUI 控制灰度、高光与拖动。个人页和徽章详情的最终视觉以[模拟器运行图](index.html#badges)为准。

## 饮食独立入口

[饮食与首页效果图](lymma-nutrition-design.png)由 ImageGen 参考运行截图，按两排三列给出首页、饮食与记录编辑页的浅深色设计。要求首页留出形象窗口，加入蓝色饮水杯，饮食页只保留一个「记录」入口。编辑页默认显示多行正文、可选附件和餐次，营养详情按需展开。数字和文字以[运行截图](index.html)为准。下方为早期两栏构图记录。

```text
Redesign the attached Lymma iPhone screenshots to show the NEW DIET tab of the very same app, presented as a single polished near-square comparison image. Exactly TWO equal-size full portrait iPhone screen captures directly side by side, slender neutral divider. LEFT = light appearance. RIGHT = dark appearance. Identical layouts and values. The first two references show the precise native toolbar and floating tab bar style. The last two show Lymma's warm palette and black calorie surface. Replace all page content and the tab bar items with the diet content specified below. No device hardware, no outer captions, no page titles outside the phones, no logo, no perspective. Full screen top to bottom including both tab bars.
A premium, restrained Chinese fitness app, legible exact Simplified Chinese. Apple iOS native SF Pro and PingFang SC, strong hierarchy. 16 pt horizontal margins and 12pt spacing. Matte warm ivory #F7F7F4 page with white smooth continuous 22pt rounded content surfaces on the left. OLED black page, elevated charcoal solid surfaces, white text on the right. Realistic Apple Liquid Glass in compact actions and navigation only, soft rim highlight, plenty of breathing room. No rainbow graphics, no neon, no marketing, no emojis or extraneous small text. Make the food photography editorial and exceptionally appetizing.
Top to bottom on EACH phone:
1. System status bar 18:10, signal, WiFi, battery. Large bold “饮食” top LEFT. Top RIGHT one compact native translucent glass capsule holding a line calendar icon then “排餐”, subtle divider and a shopping basket icon.
2. A wide elegant matte near-black card in BOTH appearances, white typography. Above the main number small bold “今日摄入”. Show big tabular number “926/2000 大卡” in ONE horizontal line with 926 dominant and the unit smaller. Under it a single thin horizontal rounded progress track filled just under half in sunshine yellow #FFCB2E. Below the bar one very neat row of three equally spaced macros, each name above the value, with the exact text “蛋白质” over “77.1 g”, “碳水” over “120.5 g”, “脂肪” over “15.1 g”. No ring, no percentages, no other values.
3. Directly below, ONE slim floating glass action bar with two equally wide controls, camera outline icon and “拍照记餐” on warm yellow selected-looking left button with dark type, then pencil-in-square icon and “手动记录” on clear glass at right.
4. One white or dark solid grouped panel of THREE tidy rows separated by hairline insets. First row: small square rounded real photograph of banana blueberry oats then the text “早餐” bold followed by “香蕉燕麦碗”, right aligned “427 大卡” then a chevron. Second row: small real photo of grilled sliced chicken breast, brown rice and broccoli then “午餐” bold followed by “黑椒鸡胸饭”, right aligned “499 大卡” then chevron. Third row: water droplet symbol, bold “饮水”, “1250 mL” and a small translucent capsule control on the right “+250 mL”.
5. ONE separate horizontal editorial recommendation card, left 54 percent aligned typography and right 46 percent a gorgeous large close-up photograph of a perfectly seared orange salmon fillet on quinoa with bright green asparagus, on a ceramic plate in natural side light. Compose photo as a curved cutout cropped into the right edge, never text over food. Exact card copy at left: “晚餐推荐” then larger bold “香煎三文鱼” then “15 分钟 · 521 大卡” then “含鱼类” with small warning outline icon. Do not include dinner in the confirmed list.
6. Native iOS floating Liquid Glass tab bar, like reference but it is critical to have EXACTLY FIVE evenly spaced items with symbol ABOVE Chinese label. In order: house “首页”, dumbbell “运动”, fork and knife “饮食”, two people “社群”, person “我的”. ONLY center third “饮食” is selected inside an inset native translucent oval highlight, amber icon and text on light, bright warm yellow icon and text on dark. All other tab icons neutral. Do not cover meal content.
Keep both screens perfectly parallel. Prioritize correct digits, distinct Chinese glyphs, all FIVE navigation icons with labels, and generous legibility.
```

## 设置与界面外观

[四屏概念稿](lymma-settings-design.png)由 ImageGen 生成。输入为「我的」和首页的浅深色实测截图，缩略图用于选择界面外观，实际应用使用 SwiftUI 形状绘制，见[分级设置](../../../docs/specs/pf-settings.md)。

```text
Design the settings flow of the Chinese Lymma iPhone fitness app by editing the attached light and dark profile and home screenshots. The user clicked the profile gear. Keep the native Apple visual language, do NOT reproduce the profile, badge cards or home page full size. A single high resolution LANDSCAPE contact sheet: 4 portrait iPhone captures side by side, equally sized, 1.88:1 canvas. Panels ONE and TWO: same Settings page, light then dark. Panels THREE and FOUR: same Appearance detail page, light then dark. Each capture is full screen top to bottom, very thin separation, NO exterior device frame, no island, no panel labels, no captions, no bottom tab bar, no poster. Exact Simplified Chinese, accurate iOS 26 design, SF / PingFang text, smooth corners, clean and premium, aligned baselines, restrained. Use an ivory grouped system background #F7F7F4, white matte list groups and near-black text in light. OLED-black ground with graphite #1C1C1E groups, white text in dark, gray secondary labels and dividers. A single small round frosted Liquid Glass native back chevron at top left below each native status bar.
Screens 1–2: Large left aligned bold page title “设置” BELOW the back button. Exactly THREE separate white (charcoal in dark) native inset-grouped list sections, no section headers. Generous 60pt row heights, 20pt continuous rounded corners, 20pt margins. Each row has a size 30pt soft square icon tile on left with one precise SF Symbol in graphite on warm gray, white on dark gray (only the appearance icon in gold on cream), then one regular iOS label and fine chevron at extreme right. Position a very small number of gray current-value labels just before the chevron, exactly as below. Leave breathing room underneath. No redundant labels.
First group: gear icon “通用” ; half sun circle icon “界面与显示” with right value “跟随系统”.
Second group: dumbbell icon “训练与计次” ; fork and knife icon “饮食偏好” ; two-person icon “社群” with right value “社区”.
Third group: checkmark shield “数据与隐私” ; circled i “关于 Lymma” with right value “0.1”. EXACTLY SEVEN ROWS TOTAL.
Screens 3–4: Back button, centered native title “界面与显示”. One elegant large matte rounded group displaying three selection controls side-by-side, the sole visual centerpiece of this detail screen. Each is a miniature stylized Lymma iPhone home-screen thumbnail with a tiny black calorie tile featuring a little golden open ring, two tiles beneath and a thin bottom bar. First preview is half light, half dark SPLIT down the middle, second preview entirely light, third preview entirely dark. Under each thumbnail a clear readable label in this order “跟随系统” “浅色” “深色” then a selection circle under the label. FIRST option selected with warm amber fine border and circular yellow tick indicator. Beneath that group have section heading “首页” then a second matte inset group containing exactly two native iOS toggle rows reading “显示天气” and “显示形象窗口”, both ON in gold with white knobs. Lots of natural empty space below like a real Apple Settings page. No explanations, no gradients, no badges, no extra rows. Do not add a save button. Aim for product quality, highest legibility and direct implementation in SwiftUI.
```
