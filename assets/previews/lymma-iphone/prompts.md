# Lymma · iPhone 图稿生成记录

使用内置 ImageGen。六组最终稿以本目录 PNG 为准。下列各段对应每次生成或局部修订的完整提示词，重新生成时画面和字形可能变化。运动人物、场景、头像和数据均为合成示例。

## [01 · 四个主入口](lymma-01-navigation.png)

首版为文生图。二次编辑只替换「我的」月度数据区，保留四个标签与周进度。

```text
Use case: ui-mockup。创作一套可以直接作为 SwiftUI 评审稿的 Lymma 高保真简体中文 iOS 运动应用。视觉气质是精锐国际运动品牌的黑白胶片编辑摄影 + 极简精确的苹果原生界面。高级、冷静、有能量、真实可用，精雕细节、超清中文、光学对齐，信息密度像真实 iPhone 17 Pro Max，绝不幼稚。大面积纯白 #FFFFFF、近白暖灰 #F7F7F4，深墨黑 #211F1C 和一抹极明亮的日光黄 #FFCB2E；暖灰辅助文字。字体为苹方 SC，字重对比明确，SF Pro Display 粗体等宽数字，整齐基线。左右 20pt 栅格，大标题 32pt，正文 16pt，细节 13pt，通透留白。图片切角 20pt 连续圆角。采用清晰细腻的 SF Symbols 图标。数据排在实底。避免外层容器，分区靠空隙和浅灰发丝线。无卡片堆砌、无彩色小图标背景、无渐变发光字、无卡通人偶、无额外营销话术、无描边阴影堆叠。画面中所有可见文字都准确简洁，严格用引号内的中文，数字不可错字，不印引号。不出现其他品牌。
制作一张超宽全景 2:1 横向大画布，建议 2400×1200，单排恰好四张精细独立完整的 iOS 竖长屏，由左至右。画布是一张横图，正视平面的数字截图集。每一屏独立竖屏 440:956，四角圆角，极细灰边，顶底严格对齐、等宽，四周与屏间仅约 14px 浅中性灰窄缝，屏幕高度占画布 97%。无手机机壳、无透视、无桌面、无外部标题或说明、无页码、无水印，确保所有屏从状态栏到安全区完整无裁切。每屏顶端相同 9:41、信号、Wi-Fi、电量，无灵动岛。
最重要：四屏底部保留完全相同的原生悬浮标签栏，横向一整块极轻的乳白 Liquid Glass 圆角长条，内有四个等距项目，图标在上、短中文在下，顺序必须是房屋「首页」、哑铃「运动」、双人「社群」、单人轮廓「我的」。对应页仅选中一项，浅黄色椭圆底 + 黑色实心图标和深字，其余是灰色细线图标和文字。不加中间按钮。各屏内容都须在底栏上方，无遮挡。
屏幕一，选中「首页」。顶左黑色粗斜体文字「Lymma」，右上是小日历图标和「12月18日 周五」。下面一行周历，严格横向七列，上排「一 二 三 四 五 六 日」，对应下排「14 15 16 17 18 19 20」，18 以黑实心圆衬白字，14和16下方各黄点。接着一张宽幅精美深黑摄影主图占约三分之一屏高，右半是侧身深蹲的成年女运动员，丸子头、白色运动短袖、黑长裤，在深灰工作室中轮廓光勾出发丝和手臂，中近景，真实奢华黑白广告摄影，主体清晰，左半黑色负空间上排白字小「今日计划」、大标题「徒手深蹲」、灰白「3 组 × 8 次」，左下中等宽日光黄胶囊黑色播放图标和「开始训练」。下面「本周进度」和右侧「查看记录 〉」，三列无边界数据「2 / 3 天」「6 组」「48 次」各配细小灰色说明「训练天数」「完成组数」「累计次数」。下方细分隔线，简洁一行时钟回转图标「上次训练」和右侧「哑铃弯举 〉」。留白。
屏幕二，选中「运动」。左上粗标题「运动」，右上小日历和「周计划」。下方长浅灰搜索栏放大镜「搜索动作或器械」。接着一行两个等宽漂亮的横向快捷按钮：黑底白色取景框图标「相机计次」和极浅灰底黑色笔图标「手动记录」。下方「动作库」配右端筛选细线图标，横排文字筛选「常用   徒手   哑铃   更多」，常用下面黄短线。四行紧凑白底动作列表，左边高级黑白影棚运动示范小方照片，中间「徒手深蹲」「哑铃弯举」「哑铃卧推」「哑铃侧平举」，对应小灰字「腿部 · 徒手」「手臂 · 哑铃」「胸部 · 哑铃」「肩部 · 哑铃」，右边精致加号圆图标。列表下方计划入口「训练计划车  〉」。实用易点。
屏幕三，选中「社群」。页首粗标题「社群」右端小日光黄实心圆加号发布。小队和发现两项文本分段「小队    发现」，小队选中一条黄短线。真实 Apple 原生白底社交动态，头像小圆形黑白照片，昵称「阿南」，小灰字「晨练小队 · 刚刚」，右侧 … ，一句中文「今天换个地方练腿。」下面一张极富质感的宽大横向照片，洒满暖色晨光、墙面长窗影的极简水泥健身房，一副黑色哑铃与卷起的芥末黄色瑜伽垫特写、木地板与空气感，无人物和字。照片下细线心形「12」、评论图标「3」、右端书签。下一条简短动态头像「小禾」，文字「明天一起练背吗？」。不出现健康读数。
屏幕四，选中「我的」。上方「我的」右上角简洁设置齿轮。中等圆形黑白侧影头像，名字「林一」配小铅笔。下方「本月训练」配右侧「12 月 ﹀」。大号墨黑数字「8 天」和极简长条形日历热力图，七列小方格，部分已练日用日光黄填充，留白清爽。下方单层白底个人功能列表，精致黑色细线图标，右边细灰箭头，正好五个「训练记录」「我的计划」「饮食记录」「角色装扮」「数据与隐私」。
```

```text
Use case: precise-object-edit。输入是一张 Lymma 四个 iPhone 一级页面并排的设计图。在这张图上只改一个小区域：最右一屏「我的」中部「本月训练」下方的星期与彩色方格数据行。这一行改成三个等宽对齐的纯白底月度数字，左右无边框，极细灰色竖分隔线。左列墨黑粗大数字「8 天」下有小灰字「训练天数」，中列「24 组」下有小灰字「完成组数」，右列「192 次」下有小灰字「累计次数」。排版完全参考最左屏的本周进度三列。去掉最右屏的小日历和色块，保留「本月训练」和「12 月 ﹀」。最右屏其余部分特别是下方五个列表项目保留。前三屏保持原图所有像素不动，保持摄影、全部字词、字号、图标、状态栏、黑白黄配色、间距和选中项不变，底栏项目仍为「首页」「运动」「社群」「我的」。保持 2:1 原始构图、四个完整等高的屏幕，不要删减任何一个屏幕，不要裁边，不要重排。
```

## [02 · 准备与记录](lymma-02-workout.png)

参照第 1 组初稿的摄影、字体和排版。

```text
Use case: ui-mockup。创作一套可以直接作为 SwiftUI 评审稿的 Lymma 高保真简体中文 iOS 运动应用。视觉气质是精锐国际运动品牌的黑白胶片编辑摄影 + 极简精确的苹果原生界面。高级、冷静、有能量、真实可用，精雕细节、超清中文、光学对齐，信息密度像真实 iPhone 17 Pro Max，绝不幼稚。大面积纯白 #FFFFFF、近白暖灰 #F7F7F4，深墨黑 #211F1C 和一抹极明亮的日光黄 #FFCB2E；暖灰辅助文字。字体为苹方 SC，字重对比明确，SF Pro Display 粗体等宽数字，整齐基线。左右 20pt 栅格，大标题 32pt，正文 16pt，细节 13pt，通透留白。图片切角 20pt 连续圆角。采用清晰细腻的 SF Symbols 图标。数据排在实底。避免外层容器，分区靠空隙和浅灰发丝线。无卡片堆砌、无彩色小图标背景、无渐变发光字、无卡通人偶、无额外营销话术、无描边阴影堆叠。画面中所有可见文字都准确简洁，严格用引号内的中文，数字不可错字，不印引号。不出现其他品牌。
以输入的四屏原稿为视觉参照，严格延续 Lymma 设计和人物摄影，但这次只输出左中右三屏，画布宽高比 3:2，建议 1920 × 1280。画布是一张横图，正视平面的数字截图集。每一屏独立竖屏 440:956，四角圆角，极细灰边，顶底严格对齐、等宽，四周与屏间仅约 14px 浅中性灰窄缝，屏幕高度占画布 97%。无手机机壳、无透视、无桌面、无外部标题或说明、无页码、无水印，确保所有屏从状态栏到安全区完整无裁切。每屏顶端相同 9:41、信号、Wi-Fi、电量，无灵动岛。 这是下钻页，所有屏都收起底部标签栏，悬浮只用于简约导航。图标细而清晰。每屏只给一个主操作以日光黄 #FFCB2E 实底 52pt 高圆胶囊、黑半粗字，左右页边距 20，贴下方安全区。所有次操作黑灰字。
左屏为从首页开始训练的动作准备页。上方近 44% 屏幕是从参考图左屏提取风格的全宽黑白运动摄影，光影细腻，左上角叠加圆形返回箭头，状态栏白色。侧面拍摄成年女运动员，黑丸子头白 T 恤黑长裤白鞋，徒手下蹲，拍到全身，深灰摄影棚，皮肤和头发轮廓光，右下角白色小圆形播放键。下半白底，粗标题「徒手深蹲」，小字「第 1 组 / 共 3 组 · 目标 8 次」。下方细分隔线，取景框小图标「侧面拍摄」，说明「让髋、膝和脚踝同时入镜」。一行 iOS 分段「前置」「后置」后置带勾。下面隐私小盾牌配「画面只在本机处理」。底部黄按钮相机图标「开始计次」，下方独立文字「直接手记」。
中屏是从运动页直接手记，不需要相机。顶栏左「取消」，居中「手动记录」。第一行左侧一张小正方形黑白深蹲缩略图，右「徒手深蹲」和灰字「更换动作 〉」。空隙后「实际完成次数」，横向一行白底中央超大黑色数字「8」和小「次」，左右各一个浅灰圆按钮黑色减号与加号。下方细分隔线，日历小图标「训练日期」右侧「今天 〉」，计时器小图标「组间休息」右侧「60 秒 〉」。下方留白。只在底部显示宽黄色主按钮「保存这一组」，小锁和「仅保存在这台 iPhone 上」。不出现识别值或识别字样。
右屏是运动页加号后打开的「训练计划车」。顶部返回箭头、居中「训练计划车」，右「编辑」。大标题「周三训练」旁小下拉符号；辅助字「2 个动作 · 6 组 · 约 18 分钟」。两行有质感的黑白缩略图、动作名、组次数值和右侧拖动符号，第一行「哑铃弯举」「3 组 × 8 次」，第二行「哑铃卧推」「3 组 × 8 次」。下面极简一行「＋ 添加动作」。下方单个很克制的浅暖灰建议区，一个小琥珀星芒图标与「计划建议」，主文「先练卧推，再做弯举」，原顺序和建议有差异，右侧小号琥珀文字操作「采纳」和「忽略」。底部日光黄主按钮「保存到周计划」，其下黑色次操作「按当前清单开练」。
```

## [03 · 相机计次](lymma-03-camera.png)

相机稿沿用前期准备页的三联构图、状态栏和黄色按钮。前期参考页未入选，重做时可用第 2 组替代。相机独占屏幕，不显示底栏。

```text
Use case: ui-mockup。为 Lymma 设计第 2 张高保真横向三联屏。参考图是第 1 组，完全延续它的三屏位置、间隙、圆角、中文排版、状态栏、日光黄主按钮。现在三屏都切换到同一深色全屏相机界面，去掉全部白色分组、插画与底部标签栏。画布 1536×1024，3:2 横版，浅灰底，三张近乎满高的 iPhone 数字截图并排等宽，外留边约 8px，中缝约 14px。正视二维截图，无实体手机外框、无外部文字标题、无编号、无透视、无水印。不要截断。精准简体中文，原生苹方和 SF Pro Rounded，极简、运动、清晰。
三张屏严格复用同一个布局，状态栏白字 9:41、电量信号。上端固定深墨黑 #211F1C 一行，左边粗白字「徒手深蹲」后跟灰白「第 1 组」，右静音喇叭系统图标。中上部为等宽取景窗口，四角各一枚细白 L 形取景标。画面采用自然真实的合成运动摄影，现代简洁的明亮公寓训练角，左侧大窗透进阳光，浅色灰墙、木地板、深色瑜伽垫。一位虚构成年女性，运动员身材，黑发丸子头、白色运动短袖 T 恤、黑色紧身长运动裤、白色运动鞋、黑腕表，侧身面向右，全身从头到双脚完整在取景框内。稍远侧面全身景，不描绘清晰可辨的五官，髋膝踝无遮挡，无文字压在人物上，不画任何骨架线或分析图表。
下半部为同一整块纯墨黑实底。中间是极大醒目的 110pt 日光黄 #FFCB2E 粗体单个数字，紧贴右下小白字单位「次」。其下状态提示占两行高度。屏幕最下在安全区内左边白字小按钮「退出」，右边更宽的日光黄圆胶囊配墨黑半粗字。三屏数字和按钮纵向位置一致。只画指定的文字。
左屏：仅这位运动者，双臂伸直向前，正在徒手深蹲下蹲位置，双脚踩实。数字「6 次」，状态为小绿圆点和白字「正在计次」，黄按钮「结束并核对」。
中屏：仍是同一人、同一机位，背景多出一名虚化路人从左后方经过，突出中断状态。仍然「6 次」，警示是浅橙实心三角叹号和浅橙字「已暂停计数」，下一行白字「画面中有多人」。黄按钮仍为「结束并核对」。
右屏：仅同一位运动者，侧身已直立，双手自然垂下，脚都在垫上。数字「7 次」。白字「待核对」，下一行灰白「已停顿 5 秒」。底部左边「继续本组」替代退出，黄按钮「核对次数」。右屏额外在顶部最左侧加关闭 ×。无休息倒计时和保存成功标记。
```

## [04 · 核对与休息](lymma-04-confirm.png)

参照第 1 组初稿，保留相机识别值和本次修改。

```text
Use case: ui-mockup。创作一套可以直接作为 SwiftUI 评审稿的 Lymma 高保真简体中文 iOS 运动应用。视觉气质是精锐国际运动品牌的黑白胶片编辑摄影 + 极简精确的苹果原生界面。高级、冷静、有能量、真实可用，精雕细节、超清中文、光学对齐，信息密度像真实 iPhone 17 Pro Max，绝不幼稚。大面积纯白 #FFFFFF、近白暖灰 #F7F7F4，深墨黑 #211F1C 和一抹极明亮的日光黄 #FFCB2E；暖灰辅助文字。字体为苹方 SC，字重对比明确，SF Pro Display 粗体等宽数字，整齐基线。左右 20pt 栅格，大标题 32pt，正文 16pt，细节 13pt，通透留白。图片切角 20pt 连续圆角。采用清晰细腻的 SF Symbols 图标。数据排在实底。避免外层容器，分区靠空隙和浅灰发丝线。无卡片堆砌、无彩色小图标背景、无渐变发光字、无卡通人偶、无额外营销话术、无描边阴影堆叠。画面中所有可见文字都准确简洁，严格用引号内的中文，数字不可错字，不印引号。不出现其他品牌。
以输入的四屏原稿为视觉参照，严格延续 Lymma 设计和人物摄影，但这次只输出左中右三屏，画布宽高比 3:2，建议 1920 × 1280。画布是一张横图，正视平面的数字截图集。每一屏独立竖屏 440:956，四角圆角，极细灰边，顶底严格对齐、等宽，四周与屏间仅约 14px 浅中性灰窄缝，屏幕高度占画布 97%。无手机机壳、无透视、无桌面、无外部标题或说明、无页码、无水印，确保所有屏从状态栏到安全区完整无裁切。每屏顶端相同 9:41、信号、Wi-Fi、电量，无灵动岛。 这是下钻页，所有屏都收起底部标签栏，悬浮只用于简约导航。图标细而清晰。每屏只给一个主操作以日光黄 #FFCB2E 实底 52pt 高圆胶囊、黑半粗字，左右页边距 20，贴下方安全区。所有次操作黑灰字。
三张是同一徒手深蹲第一组结束后连续状态。左屏和中屏都是原生白色 iOS 核对 sheet，高度约 80%，顶两角 28pt 圆角，细灰色拉杆。上方 20% 露出压暗失焦的训练相机背景，黑底白字状态栏、顶部白字「徒手深蹲  第 1 组」和静音图标，背景为模糊公寓，绝不复用首页或标签栏。请使两张 sheet 上所有元素严格对齐，尽可能简练。sheet 导航行居中标题「核对次数」、左上角「取消」。紧随其后一行左侧 72pt 圆角小方图为原稿的黑白摄影深蹲运动员，右边「徒手深蹲」，下行「相机识别 7 次」。细灰分隔。核心编辑区完整白底，上行居中小字「实际完成次数」，正中墨黑超大粗体「8」贴小单位「次」，两侧分别是浅灰圆形减号和加号选择按钮。留白舒展。底部仅一枚黄色主按钮，下方灰色小锁及「仅保存在这台 iPhone 上」。
左屏为调整后的正常状态，宽黄主按钮「保存这一组」。不要任何错误、勾选或成功提示。
中屏为刚刚保存失败时，编辑数值仍是 8，原始值仍是 7。仅增加红色圆叉图标和红字「未保存，次数已保留」紧邻编辑区域下方。黄色主按钮变为「重试保存」。前两屏不出现任何计时数字。
右屏为保存成功后组间休息页面。极简纯白背景，顶部左圆形返回箭头，居中标题「组间休息」。一枚小绿圆勾和绿色文字「第 1 组已保存 · 8 次」。中间极具设计感的蓝色 #1864BE 极细圆环进度表，圆周 85% 为蓝色其余淡灰，内有蓝色小秒表图标、墨黑超大等宽时间「00:51」，下方小灰字「剩余时间」。圆环下方并列「+15 秒」和「跳过休息」，黑字小图标次操作。再往下细分隔，一行靠左同款黑白照片小缩略图，「下一组 · 徒手深蹲」下方「第 2 组 / 共 3 组 · 8 次」。底部日光黄整宽主按钮「开始第 2 组」。
```

## [05 · 复盘与周计划](lymma-05-history.png)

参照第 1 组初稿。二次编辑修正本机保存标记和周历。

```text
Use case: ui-mockup。创作一套可以直接作为 SwiftUI 评审稿的 Lymma 高保真简体中文 iOS 运动应用。视觉气质是精锐国际运动品牌的黑白胶片编辑摄影 + 极简精确的苹果原生界面。高级、冷静、有能量、真实可用，精雕细节、超清中文、光学对齐，信息密度像真实 iPhone 17 Pro Max，绝不幼稚。大面积纯白 #FFFFFF、近白暖灰 #F7F7F4，深墨黑 #211F1C 和一抹极明亮的日光黄 #FFCB2E；暖灰辅助文字。字体为苹方 SC，字重对比明确，SF Pro Display 粗体等宽数字，整齐基线。左右 20pt 栅格，大标题 32pt，正文 16pt，细节 13pt，通透留白。图片切角 20pt 连续圆角。采用清晰细腻的 SF Symbols 图标。数据排在实底。避免外层容器，分区靠空隙和浅灰发丝线。无卡片堆砌、无彩色小图标背景、无渐变发光字、无卡通人偶、无额外营销话术、无描边阴影堆叠。画面中所有可见文字都准确简洁，严格用引号内的中文，数字不可错字，不印引号。不出现其他品牌。
以所附的四屏原稿为同一个应用的视觉参照，延续相同设计语言，但这次只输出左中右三屏，横图宽高比 3:2，建议 1920 × 1280。画布是一张横图，正视平面的数字截图集。每一屏独立竖屏 440:956，四角圆角，极细灰边，顶底严格对齐、等宽，四周与屏间仅约 14px 浅中性灰窄缝，屏幕高度占画布 97%。无手机机壳、无透视、无桌面、无外部标题或说明、无页码、无水印，确保所有屏从状态栏到安全区完整无裁切。每屏顶端相同 9:41、信号、Wi-Fi、电量，无灵动岛。 全是下钻详情页，所有屏都没有底部标签栏，左上角细返回箭头。主按钮为日光黄 #FFCB2E 实底 52pt 高圆胶囊、黑半粗字，左右页边距 20，位于下方安全区。次操作精致小文字。
左屏是刚完成训练的「训练复盘」。最上方亮色导航栏，标题居中，右上角分享图标。下方是宽幅黑白照片，照片右部展示参考图首页同样的黑白侧身女运动员在深灰色摄影棚中完成徒手深蹲，左侧暗部放白字「徒手深蹲」，黄色小圆勾配白字「已保存到本机」。图片下两列漂亮的超大黑色数字「3 组」「24 次」，分别配小灰字「完成组数」「累计次数」。下方「逐组记录」右侧小灰字「本人确认」。三行极简列表，左边「第 1 组」「第 2 组」「第 3 组」，中间三条完全等长的短深灰条，右边每行都是「8 次 〉」。底部「训练时长」右侧小表图标旁「Apple Watch  12:48」。底部黄色主按钮「完成」，不要造其他指数。
中屏是「训练记录」。导航右侧筛选，下面横排月份切换左右箭头和「2026 年 12 月」。一行极大数字「9 天」「27 组」「216 次」搭配「训练天数」「完成组数」「累计次数」。下方一条精致的月份日期选择条，上排「一 二 三 四 五 六 日」，下排「14 15 16 17 18 19 20」，18黑圆白字，14、16、18下有小黄点。下方白底时间顺序列表「12月18日 周五」配黑白缩略图「徒手深蹲」与「3 组 · 24 次 〉」；「12月16日 周三」配哑铃照片「哑铃弯举」与「3 组 · 24 次 〉」；「12月14日 周一」配哑铃照片「哑铃卧推」与「3 组 · 24 次 〉」。细腻浅灰分隔线。底部一个小锁图标和「本机记录」。
右屏是「周计划」，上方右侧文字「编辑」。页首标题「12月14日 – 20日」，下面进度极大数字「3 / 3 天」右侧黑字「本周已完成」，下方三段等宽的细黄进度条。极简七日纵向列表，按从上到下七行。第一行「周一  14   哑铃卧推」右小绿圆勾。第二行「周二  15   休息」。第三行「周三  16   哑铃弯举」小绿圆勾。第四行「周四  17   休息」。第五行「周五  18   徒手深蹲」小绿圆勾，18 黑圆白字。第六行「周六  19   休息」。第七行「周日  20   休息」。休息灰字。下面宽黄色主按钮「复制到下周」。
```

```text
Use case: precise-object-edit。对所附 Lymma 三联屏仅做两处细微修正，输出原图大小。第一处，在左屏的深蹲照片上，「已保存到本机」左边的黄色圆形勾号改成薄荷绿色圆形勾号 #62DCA2，勾仍为墨黑。第二处，中屏的横向日历栏表示本周已训练的三个日期，原有 14、16 下的黄色小圆点保留，并在黑色 18 日期圆的正下方增加一枚同样的黄色小圆点，18 仍保留。14、16、18 有点，15、17、19、20 无点。仅修改这两个小细节。完整保留其余画面，左右中三张屏幕完整不裁切，文字、字形、摄影、数据、黄按钮、尺寸、边距和分隔都和参考原图完全一致。不要添加其他元素。
```

## [06 · 分享、饮食与隐私](lymma-06-personal.png)

参照第 1 组初稿。菜名与热量示例取自仓库的菜谱种子库。

```text
Use case: ui-mockup。创作一套可以直接作为 SwiftUI 评审稿的 Lymma 高保真简体中文 iOS 运动应用。视觉气质是精锐国际运动品牌的黑白胶片编辑摄影 + 极简精确的苹果原生界面。高级、冷静、有能量、真实可用，精雕细节、超清中文、光学对齐，信息密度像真实 iPhone 17 Pro Max，绝不幼稚。大面积纯白 #FFFFFF、近白暖灰 #F7F7F4，深墨黑 #211F1C 和一抹极明亮的日光黄 #FFCB2E；暖灰辅助文字。字体为苹方 SC，字重对比明确，SF Pro Display 粗体等宽数字，整齐基线。左右 20pt 栅格，大标题 32pt，正文 16pt，细节 13pt，通透留白。图片切角 20pt 连续圆角。采用清晰细腻的 SF Symbols 图标。数据排在实底。避免外层容器，分区靠空隙和浅灰发丝线。无卡片堆砌、无彩色小图标背景、无渐变发光字、无卡通人偶、无额外营销话术、无描边阴影堆叠。画面中所有可见文字都准确简洁，严格用引号内的中文，数字不可错字，不印引号。不出现其他品牌。
以所附的四屏原稿为同一个应用的视觉参照，延续相同设计语言，但这次只输出左中右三屏，横图宽高比 3:2，建议 1920 × 1280。画布是一张横图，正视平面的数字截图集。每一屏独立竖屏 440:956，四角圆角，极细灰边，顶底严格对齐、等宽，四周与屏间仅约 14px 浅中性灰窄缝，屏幕高度占画布 97%。无手机机壳、无透视、无桌面、无外部标题或说明、无页码、无水印，确保所有屏从状态栏到安全区完整无裁切。每屏顶端相同 9:41、信号、Wi-Fi、电量，无灵动岛。 全是下钻详情页，所有屏都没有底部标签栏，左上角细返回箭头。主按钮为日光黄 #FFCB2E 实底 52pt 高圆胶囊、黑半粗字，左右页边距 20，位于下方安全区。次操作精致小文字。
左屏是「发布预览」，左上角「取消」而非箭头，来自社群。头像为参考图我的页面林一的同款黑白头像，「林一」，灰色小字「仅小队可见」。下方正文「今天的深蹲完成了！」。一张完整高质感横向分享图，原创暖调阳光下木地板上的黑色运动水壶、黄色卷起的瑜伽垫和叠好的白毛巾，长窗影，高端运动品牌静物摄影，照片不要字。下面单行双人图标「发布到」右侧「晨练小队 〉」。锁图标旁灰字「仅分享上方的文字和图片」。底部主按钮「确认发布」。严禁出现健康数据、具体训练时刻、胸卡、夸张贴纸。
中屏为「饮食记录」，右上角日历图标。上方大标题「今天」和一行快速入口，取景图标「拍照记餐」、小钢笔图标「手动记录」，各自轻灰底。中部「今日已记录」，下面左侧为燕麦香蕉蓝莓小圆角照片，中间「早餐」和「燕麦乳清香蕉能量碗」，右端深灰「427 kcal」。一条极细横线。接着小标题「午餐推荐」右边「换一道」小旋转箭头，下方大幅明亮自然美食摄影，陶瓷碗里煎豆腐金黄方块、毛豆、藜麦、焯水菠菜，乳白石材背景俯拍。白底文字标题「煎老豆腐毛豆藜麦能量碗」，下方「15 分钟 · 1 人份」，过敏信息清楚的深琥珀色小三角叹号配「含大豆」。下方宽黄色主按钮「查看菜谱」。已记录与推荐在排版上须清晰区分。
右屏「数据与隐私」，纯白背景，内容为清爽的原生 iOS List，发丝线分隔，图标黑色细线。灰色小节「系统权限」下方两行「相机」右侧「已允许 〉」、「Apple 健康」右侧「管理 〉」。第二节「照片识别」下方一行「发送照片前」右侧锁和「每次确认」，说明「训练视频只在本机处理」。第三节「记录与分享」下面三行「本机训练记录 〉」「小队发布记录 〉」「私有备份」右边「未启用」。页脚小灰字「各项权限可单独管理」。不要添加全部授权按钮，不要删除按钮。
```

## 首页概览 · 2026-12-18

[首页浅深色定稿](lymma-home-overview.png)由内置 ImageGen 生成，用于[首页实现](../../../docs/specs/pf-home-overview.md)。以下按生成顺序记录调整过程，以最后的浅深色对照稿为准。消耗为演示数值，训练天数从本机日记计算。

```text
Use case: ui-mockup. Create ONE polished pixel-perfect native iOS Chinese fitness app HOME dashboard screen for Lymma. Full bleed portrait 9:19.5 ratio, edge to edge single front-facing screenshot, all four cards and tab bar fully visible. No frame, no hardware, no marketing caption. Beautiful, premium restrained modern Apple human interface, purposeful asymmetric typography, precision alignments, confident SF Pro and PingFang SC, correct highly legible Simplified Chinese, 20pt side gutters. System status bar 9:41. Background #F4F4F2 soft warm light grey. No photos, no people, no hero illustrations, no calendar, NO dates, NO motivational copy. All text below verbatim, do not add design annotations.
Header: large heavy italic black wordmark “Lymma” left. Right small black square.and.pencil icon with “手动记录” and separate history icon clock.arrow.circlepath.
Four full width stacked cards with restrained rounded 22pt corners and 14pt spacing, no strokes, no floating shadows.
1. Largest hero card is a clean matte almost black #211F1C, a single large perfectly round workout progress ring LEFT. 2/3 bright sunflower yellow #FFCB2E arc with round caps clockwise from noon, one third charcoal track. Subtle fine precision ticks inside, center large white “67%” over small “完成度”. On right white “今日目标” with slim sliders symbol. Large bold white “2 / 3 组” with first number dominant. Below small light grey “累计 16 次”. No other metrics.
2. White weather card. On left a minimalist SF golden sun icon with “18°” in big black type, “晴”. Thin vertical divider. On right bold “今日天气” followed by a subtle “示例” and chevron. Two short lines with delicate shirt and runner icon respectively, “薄长袖，备一件外套” and “适合户外慢跑”. No landscape.
3. White compact plan card. Bold “今日计划” on top left. Below simple text “徒手深蹲” then “3 组 × 8 次”. At right single sunny yellow pill with black play icon and bold “继续训练”. No thumbnails.
4. White weekly progress card. Bold “本周进度” left, right “2 / 3 天” and small chevron. Subheading “三分化 · 第 2 阶段” and a short quiet secondary “5 组 · 40 次”. Across bottom a sleek horizontal three-segment stage indicator with labels “腿” “推” “拉”, first segment black completed with checkmark, second current warm cream-yellow with amber text and dot, third neutral gray. No day names.
Bottom native iOS translucent capsule TabView with four equally spaced SF Symbols and small text labels “首页”, “运动”, “社群”, “我的”; selected home amber tint with neutral raised background, others black. Stable solid cards. Crisp elegant utility, natural spacing, minimal.
```

### 调整为当日活动消耗

```text
Use case: ui-mockup. Edit this full iPhone screenshot of the Lymma app to be a polished Apple-native activity calorie dashboard. Keep the precise same full-bleed portrait composition, typography, matte dark ink, white, yellow, understated premium styling and the four native tab labels at bottom. Exact Simplified Chinese. Absolutely NO sets, reps, “组” or “次” anywhere, no photos or calendar. Preserve the header, time, the entire weather card (18° 晴) and all four tab items. Only these edits:
1. On the first black card keep the big 67% golden progress ring with precision tick marks and “完成度” at left. At right, use top line “今日消耗” with a small muted “示例” beside it. Middle line ONLY the large bold number “335” followed by smaller bold unit “大卡”. Underneath place a small slider symbol and the caption “目标 500 大卡”. No ratio, no slash, NO other statistics, no rep units.
2. The third white card should have the title “今日计划”. Below show “腿部训练” then muted “徒手深蹲” as simple text, no picture, no numbers, with a single yellow pill button black play symbol “开始训练” at right.
3. The fourth white card has “本周进度” on left and “2 / 3 天” chevron on right. Next row only “三分化 · 第 2 阶段” then the original distinctive 3 flat chevron segments with labels “腿” checked, “推” highlighted with dot, “拉” in grey. Delete the old line showing sets and repetitions completely and adjust spacing.
Clean real-world native app, no added text, no artifacts, all content visible.
```

### 精简计划

```text
Use case: ui-mockup. Refine this same full height iPhone screenshot for Lymma. The aim is premium, minimalist, fewer secondary labels and NO exercise names on the dashboard. Keep the same 9:19 portrait canvas, black yellow and warm gray colors, 4-panel layout, all other numbers and the native four tabs. Make these precise changes.
On the third white panel REMOVE the small gray line “徒手深蹲” entirely. This panel contains ONLY the bold title “今日计划”, one black subheadline “腿部训练” under it, and the yellow capsule with black play icon and “开始训练” on the right centered vertically against the two lines. Absolutely nothing else here. No extra words, no pictures. Preserve intentional whitespace.
In the black energy panel keep crisp yellow progress ring “67%” only in center, remove small “完成度”. Right side “今日消耗” and muted “示例”, then “335 大卡”, and a sliders icon with “目标 500 大卡”. Weather card “18° 晴”, “今日天气” “示例”, shirt icon “薄长袖，备一件外套”, runner icon “适合户外慢跑”. Keep the same weekly progress card (本周进度, 2 / 3 天, 三分化 · 第 2 阶段, three clean segments 腿 推 拉), same 4 native tab items 首页 运动 社群 我的. Do not add labels. Generous consistent side gutters, typography not tiny, high fidelity, full screen.
```

### 每周圆环

```text
Use case: ui-mockup. Refine ONLY the bottom white "本周进度" card immediately above the tabs on this native iOS Lymma full-screen portrait mockup. Preserve the rest exactly, including header, 67% calorie card, weather, compact workout plan and native tabs. Replace the entire old weekly progress block with a quieter, minimal elegant white horizontal card, NO segments, no bars, no arrows between stages, no individual stage chips, NO timeline or calendar, no subscript counts. On the LEFT of this fourth panel place one small beautiful circular progress ring (~88pt diameter, half the hero ring diameter) like the upper ring: two thirds smoothly filled in warm golden yellow starting at 12 o'clock clockwise, remaining third is very light grey. At center bold black “2/3” and small “天”. On the RIGHT of ring align a short two-line hierarchy with generous clean whitespace: first bold “本周进度” with a single discreet chevron at the far trailing side, second “三分化 · 腿部” and directly below as a restrained secondary line “下次练推”. Clear simplified Chinese, no duplicate text. Center the card's contents, intentional spacing around ring and consistent gutters and heights throughout screen. Remove all elements of the old “腿 推 拉” horizontal bar. Keep distinctive ink black, sunflower yellow, warm muted grey and white native design, all four stacked white/black panels fully visible, NO added labels.
```

### 合并目标和消耗

```text
Use case: ui-mockup. A precise typography edit to this native Chinese Lymma mobile app dashboard screenshot. Keep all 4 panels, spacing, fonts, yellow rings, weather, buttons, status bar and tabs. Edit the upper black panel at right of the progress ring to have ONLY TWO LINES: first line “今日消耗” with one small sliders icon and discreet inline “示例”; second line must read EXACTLY “335/500 大卡” as a single uninterrupted line, 335 large bold white, slash 500 slightly smaller bold white, unit 大卡 inline. Widen the right hand column or make the circle slightly smaller to fit. The whole expression must use slash "/" and show both numbers. Remove the previous separate line labeled 目标 entirely. No other text in the black block besides “67%” in the center of the yellow ring. The small bottom weekly ring label should also use “2/3 天”. In the weekly panel keep title 本周进度, show “三分化 · 腿部” and replace the small bottom caption with “下次 · 推”. Clean, restrained, no decorative text. Preserve sharp typography at full original height, no cropping.
```

### 深色对照

```text
Use case: ui-mockup. Generate the native iOS dark appearance counterpart of the same Lymma screenshot, same size and spacing, no changes to content or layout. Midnight true black canvas #000, opaque charcoal #1C1C1E cards and warmer raised deep ink #252320 for the upper card, neutral dark translucent system tab bar at bottom, high contrast white primary labels, light grey secondary labels, white brand wordmark, white status bar. Retain the golden yellow progress arcs, dark graphite tracks, sun, and yellow primary CTA filled with black text and play symbol. Amber light selected tab, white other icons. Preserve all typography size and consistent premium restrained hierarchy. Hero only 67% and “今日消耗” “示例” and “335/500 大卡” on one numeric line, no other subtitle. Weather icon “18°” “晴” and 2 concise advice lines, compact 今日计划 with only 腿部训练 and 开始训练, weekly small golden ring “2/3天” 本周进度 三分化 · 腿部 下次 · 推, four tabs 首页 运动 社群 我的. Same exact rounded corners. Do not add halos, gradients, glossy surfaces or thin bright outlines. Full-height screenshot without hardware.
```

### 正式界面浅深色稿

```text
Use case: ui-mockup. Deliver ONE high fidelity nearly square comparison plate with these two screenshots side by side exactly as given at equal full height, light appearance on LEFT, dark on RIGHT, each takes up exactly half the width. No device frame, no margin, no outside labels, no title, no mockup shadows. Precise final shipping UI cleanup: REMOVE all the little example tags (“示例”) from both the calorie header and the weather header. There should be absolutely NO “示例” text, no testing tags, no source labels, no footnotes anywhere. Leave negative space where removed. Every other detail should remain: status bar, Lymma, square.and.pencil 手动记录 and history icon; card 1: yellow ring “67%”, “今日消耗” with sliders icon and single bold line “335/500 大卡”, NO other words. Card 2: sun, “18°”, “晴”, “今日天气” and chevron only, shirt “薄长袖，备一件外套”, runner “适合户外慢跑”. Card 3: “今日计划”, “腿部训练”, yellow play button “开始训练” ONLY. Card 4: smaller yellow ring “2/3天”, “本周进度” and chevron, “三分化 · 腿部”, “下次 · 推”. Identical matching tabs on bottom of each including 首页 运动 社群 我的. No extra text. Preserve exact vertical aspect ratio and full content for each. Clean and crisp, actual Apple-native iPhone screenshots, calm generous margins, only purposeful text.
```

### 周进度精简定稿

```text
Use case: ui-mockup. Surgical edit of BOTH weekly cards in this dual iOS light and dark dashboard screenshot, retain the full image size, square two-screen composition, crisp layout and every other detail. On each bottom card containing the small 2/3天 ring, DELETE the entire third text line which reads “下次 · 推”. No replacement, no caption. Beside the ring, vertically center ONLY the following 2 lines as one group: first “本周进度” aligned to a chevron at far right; second “三分化 · 腿部”. Keep the 2/3天 rings. Nothing else on either weekly card. Retain all 4 tabs and ALL other content of the original light and dark screens exactly, in particular preserve “335/500 大卡” on a SINGLE line, NOT a separate target. No 示例 tags, no exercise names, no new labels anywhere.
```
