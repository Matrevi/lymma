# 墨驰 · 游戏风格图片交接

[用户提供的三视图](mochi-reference.png) · [行为规格](../../../../docs/specs/pf-mochi-frames.md) · [应用正面帧](../../../../apps/ios/Resources/Photography.xcassets/lymma-mochi-front.imageset/lymma-mochi-front.png) · [选帧规则](../../../../apps/ios/Features/DesignSystem/MochiFrames.swift)

[应用渲染的六帧对照](mochi-contact-sheet.png) · [左前方预览](mochi-picker-left.png) · [右前方深色预览](mochi-picker-right-dark.png) · [改版前](mochi-room-before.png) · [日间小屋](mochi-room-day.png) · [夜间小屋](mochi-room-night.png) · [跳绳](mochi-room-skip.png) · [电脑前](mochi-room-game.png) · [经过机箱后方](mochi-room-behind-desk.png)

## 造型与运行方式

以新三视图为母稿。正面保留单边露齿笑、两道颊红、琥珀眼、侧分刘海、立耳和左胸白色闪电。肤色有暖调，鼻口浅色，耳窝、发下、下颌和训练服边缘要有阴影。黑色发束以大块柔光表现。手机按场景显示图中的造型，姿势图自带高光和暗部，不需要下载模型或在线推理。

八个角度均为独立绘制。向画面右侧为正。每个方向覆盖中心角左右 22.5°，角色横拖一圈会切换八次。45° 为交互目标方向，原画按视觉角度绘制，未经过三维相机标定。检查形象时建议比较两侧的脸颊、鼻梁、发缝、胸标、辫子与脚底。图与图之间存在细节差异，特别是侧视的发卷和闪电形状。

## 图片清单

| 图集 | 从左到右、从上到下 | 用途 |
| --- | --- | --- |
| [基准三向](mochi-base.png) | 正、左、背 | 正面也是静帧和头像的来源 |
| [前斜视图](mochi-angles.png) | 左前、右前 | 两个 45° 检查角度 |
| [后斜与右侧](mochi-rear.png) | 左后、右侧、右后 | 补齐一周 |
| [问候](mochi-wave.png) | 抬手、举手、外挥 | 正面轻点后按时间选帧 |
| [表情](mochi-expressions.png) | 闭眼、小、中、大 | 截取眼口局部，与正面动作帧对齐 |
| [小屋活动](mochi-play.png) | 掌机、睡眠 | 掌机为上一版素材，睡眠时头朝枕头 |
| [跳绳](mochi-skip.png) | 蓄力、离地 | 每帧 528 × 640，绳弧由两侧握柄端点连接 |
| [电脑前背影](mochi-desk-left.png) | 黑色鬃辫、耳机、座椅与尾巴 | 528 × 768，以脚轮为基准，手臂朝键鼠方向 |
| [显示器画面](../mochi-arena.png) | 原创第一人称射击游戏静帧 | 贴入房间母版，随三套光照一起导出 |
| [原电竞坐姿](mochi-esports.png) | 耳机、手柄与电竞椅 | 上一版存档，未装入 App |
| [锻炼](mochi-sport.png) | 伸展、下放、上举 | 两侧手中含哑铃 |
| [移动](mochi-walk.png) | 左行两帧、右行两帧 | 和同向站姿配合使用 |

原图和内置图像生成工具的透明 PNG 都留在本目录。首批八张图集引用同一张用户三视图。跳绳、电竞坐姿引用这些同源透明角色帧。移动端按透明轮廓分格、等比放入固定画布，足底留 2% 空白，基准是脚和躯干中心，尾巴不参与居中。正面与各方向采用 672 × 896，问候 480 × 640，锻炼 432 × 576，步态 360 × 480，电脑前 528 × 768，睡眠 552 × 320，头像 256 × 256。项目打包只需 `lymma-mochi-*` 图片集。原始图集和旧版对照都不加入应用包。用户提供的参考仅用于本项目，公开分发前仍按[素材来源规则](../../README.md#版本与来源)确认适用权利。

## 出图提示

使用内置 image_gen，透明背景。每张图的提示由对应通用段和分图段顺序拼接。下列为实际英文输入。

### 方向图集

```text
Use case: identity-preserve. Asset type: one high-resolution transparent game sprite sheet of Mochi. Reference / edit target: uploaded three-view render, the user's original mascot. Keep the EXACT character design, proportions, dark swooping hair locks and top curl sweeping toward viewer's right in front view, single central braid at back, peach ears, large amber eyes with two white glints, coral double cheek strokes, cream muzzle, small confident one-sided tooth smile, muscular toy limbs, black rounded mitten hooves, black fitted sleeveless wrestling singlet with double white side stripes, sole white lightning bolt on character's anatomical LEFT chest, black hooves and tail. Warm medium honey-peach skin and subtle peach scatter in soft ambient occlusion, rich dimensional game key art. Softbox key above camera left, subtle lower bounce, matte satin materials. Match the attached shading extremely closely. Do not lighten skin to white. No cartoon outlines. Orthographic eye level full figures, even scale, heads and feet exactly aligned, plenty of CLEAR transparent gaps between them, no overlap. Each figure occupies 92% of image height. No floor, no scenery, no extra items, no text, no contact shadow on ground, no grid, no panels or dividers. TRUE transparent background, crisp silhouettes, no fringe, all body parts inside frame.
```

`mochi-base.png`

```text
Remove the white studio backdrop from the exact uploaded turnaround leaving all three full figures in place. Copy each one exactly, including the face, shading, hair, tail, pose and garment. A wide landscape strip. Left is straight front view, middle is strict left profile with nose facing screen LEFT, right is straight back view. Absolutely no redesign.
```

`mochi-angles.png`

```text
Create the two missing FRONT THREE-QUARTER obliques. ONE ROW of exactly TWO separate full body figures in landscape 3:2. First at x=25% looking toward screen LEFT at 45 degrees, second at x=75% looking toward screen RIGHT at 45 degrees. They face slightly outwards, both eyes visible on both. Rotate entire body with head, arms resting at sides and feet planted like reference. Avoid a full profile or straight-on angle. Hair part and curl are asymmetric, slight smile and white lightning stay on the same physical side of the body for both views. On the right-facing view the lightning is close to far shoulder, hidden if needed.
```

`mochi-rear.png`

```text
Create a wide panoramic single row of exactly THREE separate figures at the three REQUIRED new angles. Left cell: BACK three-quarter view looking towards screen LEFT, yaw 135 degrees, see back, central braid, back of arms and tail and little of left cheek. Middle cell: EXACTLY a strict RIGHT PROFILE, facing screen RIGHT, muzzle on the RIGHT, tail on the left, ONLY ONE eye visible. Third cell: BACK three-quarter view looking towards screen RIGHT, yaw 135 degrees from front, see braid and back and right ear. Back views are facing away, turned 45 degrees from straight back, no eyes or chest icon on backs. Rotate entire body along with head, arms resting and hooves planted identical to reference.
```

### 问候与表情

```text
Use case: identity-preserve. Asset type: transparent sprite atlas for a game. Input image: exact character identity reference, the user's own Mochi turnaround, match LEFT figure. Keep the exact same figurine, peach, warm honey skin (never pale white), cream muzzle, confident cheeky little tooth grin, amber eyes with two white glints, thick square dark eyebrows, two short coral strokes per cheek, top curl, soft swooping dark locks, peach ears, very soft key light from above left, gentle occlusion, same satin 3D game rendering, no line art. Preserve black singlet with one tiny white chest lightning bolt and two white side stripes, feet and mitten hands like black hooves when shown. Orthographic. Exact same proportions, no perspective variations. TRUE transparent background. No floor, no shadows on ground, no scenery, no grid, no captions, no outlines, no extra props. Images have adequate transparent separation, silhouettes never cut off or touching.
```

`mochi-wave.png`

```text
Make a precision registered character animation strip in landscape 2.2:1, one row of exactly THREE distinct, SEPARATE full-body sprites. They are 3 KEYFRAMES of a wave greeting. ALL THREE FACE US STRAIGHT ON like the LEFT reference. Keep the entire head, face, torso, legs, tail, lighting, scale, and opposite arm IDENTICAL in every frame. Vary ONLY his right arm, visible at the LEFT of the picture for each character. Frame 1 at x=17%: halfway lifting right bent arm OUT to screen-left at waist level, mitten hoof level with waist. Frame 2 at x=50%: cheerful wave, right forearm vertical with the round black mitten hoof beside his ear just OUTSIDE his cheek. Frame 3 at x=83%: waving that same raised hoof tilted outward away from cheek 25°, elbow stays up. Hands MUST remain the same single rounded black hoof with NO fingers, no digits. NEVER cover the cheek, leave empty space between raised arm and face. Identical closed asymmetrical smirk in all. Opposite arm resting, lightning on screen right. The goal is a clean sprite strip with no occlusion. NO side views, NO motion lines.
```

`mochi-expressions.png`

```text
Create a facial expression sprite atlas. SQUARE 2 by 2 contact sheet, EXACTLY FOUR SEPARATE CLOSE UP portraits of JUST THE HEAD in four equal quadrants, centered in each quadrant. STRAIGHT-ON FRONT face like the leftmost original in ALL four quadrants. Fill each cell with full hair, ears and chin, no torso. REPEAT identical lighting and angles. Left upper: his eyelids are fully closed naturally for a blink with a curved dark thin lash on each, reference smile. Right upper: eyes wide open, small open smile saying 'ee', very narrow opening. Bottom left: eyes open, mouth smiling medium open for speech with hint of white teeth on top and pink tongue. Bottom right: eyes open, mouth wide open saying a friendly 'aah', teeth on top, dark mouth interior and pink tongue. Keep his SAME creamy muzzle with two tiny nostrils, prominent straight black eyebrows, cheeks, grin width etc. NO hands, limbs, body, neck, or text.
```

### 活动与移动

```text
Use case: identity-preserve. Asset type: clean transparent sprite sheet for a fitness app game with the user's own original mascot. Input image: EXACT 3D look and identity reference, not the requested poses. Preserve his proportions, large swooped black sculpted hair locks, upright horse ears with pink interiors, warm honey-peach skin with soft occlusion, double coral blush stripes on both cheeks, confident expression with a little one-sided tooth smile, amber eyes with double white glints, same creamy rounded muzzle, substantial muscular chibi body, black sleeveless athletic singlet with double narrow white side stripes and single white lightning on his left chest, rounded black hoof mittens with no fingers, black hoof feet and curled black horsetail. Gentle warm directional daylight from upper left. Match its high quality, rounded plush satin 3D render closely. Slightly down-facing orthographic camera, as if looking down on a miniature diorama. Genuine transparent background. NO extra props, NO furniture, no ground, shadows on ground, text, labels, separators, grid lines, sticker outlines or scenery. Leave enough empty space between figures so they do NOT TOUCH. Entire figures inside frame with a small transparent margin.
```

`mochi-play.png`

```text
Make one WIDE landscape strip of exactly TWO separate images side by side of the exact same character. LEFT HALF: Relaxed sitting with his legs out in front, knees a little bent, looking down happily at a small dark handheld games console held by BOTH hoof mittens, facing camera and turned 20 degrees to our right. He is seated on an invisible surface, no chair or sofa. RIGHT HALF: same character sound asleep, lying down on his side horizontally, with eyes fully closed facing camera, soft smile, no console. Head on the RIGHT, curled up in a small relaxed ball, legs towards the left, one front hoof tucked under his cheek. His black suit, full body, hair, ears and tail visible, no pillow, blanket or bed. Both figures are the SAME length from head to toe.
```

`mochi-sport.png`

```text
Make one wide horizontal panoramic strip of exactly THREE distinct poses. Left to right: 1. A morning side stretch standing on both feet, his right arm raised high over his head, torso bending to viewer's right, other hand on hip. 2. Lifting two little dark gray dumbbells with gold end dots, one in each hand, elbows by sides, forearms at waist slightly spread out. 3. Same as second but both elbows flexed in a biceps curl with the same dumbbells at shoulder level, forearms nearly vertical, cheerful smile. Each sprite stands straight facing the camera on the same foot line; one row only. Do NOT crop top or bottom. Equally spaced.
```

`mochi-walk.png`

```text
Create one SQUARE game sprite atlas with precisely FOUR full-body walking key poses in a 2 x 2 grid of four equal cells, a WALK CYCLE. Entire character including feet and hair centered in every quadrant, same scale all four, body and head in three-quarter side view. Top row looks and travels toward LEFT, bottom row looks and travels toward RIGHT. Arms swinging opposite to legs, head remains level. Top left: facing LEFT, walking with near leg extended forward, far leg back, near arm back. Top right: facing LEFT, far leg extended forward, near leg back, near arm FORWARD. Bottom left: facing RIGHT, walking with near leg forward toward screen RIGHT, near arm back. Bottom right: facing RIGHT, far leg forward, near arm FORWARD, near leg back. Push the legs clearly apart in all frames. No props or motion lines. NO action or background other than each character; ample space between sprites. Maintain character design.
```

### 跳绳与上一版坐姿

跳绳引用应用正面帧。两张姿势分别按原图的躯干中心 401、1160 水平居中，头顶和脚底各留约 2%。绳柄坐标和绳弧方向见[绘制代码](../../../../apps/ios/Features/Today/MochiRoom/RoomAccessories.swift)。

> Create a production-ready transparent PNG sprite pair for the supplied original Lymma pony mascot. Wide landscape canvas with two full body poses side by side, a clear transparent gap down the middle. The provided straight-front PNG is the identity master. Reproduce this exact character's face, one-sided smirk, cheek markings, black waved forelock, amber eyes, ears, proportions, warm peach skin, white lightning bolt on its own left chest, piping, black hoof shoes, black rounded mitten gloves, sculpted soft 3D game lighting. Two near-identical front facing poses for skipping rope. Eyes forward, both arms down and opened out symmetrically, black gloves well away from hips each holding a short golden jump-rope handle pointing horizontally OUT to the sides. No line or actual rope at all, just the two little gold handles in each pose. Feet close together. Left pose: feet together, knees slightly flexed, about to jump, body centered. Right pose: both feet sprung off the floor together and toes down, heels pulled back very slightly, longer legs, same symmetric low arm position, same head, expression and scale. No ground or shadows or graphics or text. All ear tips and both handles and both feet complete with margins. Two separate, consistent cutouts isolated on empty TRANSPARENT background.

电竞坐姿引用正面帧、原掌机坐姿和左后方帧，人物与椅子整体落地。

> A single isolated full-body PNG sprite of the supplied original Lymma pony athlete mascot sitting in a black futuristic padded esports swivel chair with sporty yellow gold piping, from a side view almost in profile facing to the RIGHT side of the image. The pony is wearing black gamer headphones with subtle luminous cyan rings around the cups, visible pointy horse ears, and holding one little black game controller with two grips in his two black gloved hooves out in front of his belly. He is looking happily and slightly upward toward a monitor OFFSCREEN on the right. The references show exactly the same character's front, sitting and rear views to keep warm peach skin, golden eyes, round muzzle with grin, eyebrows, blushing cheek marks, flowing sculpted black mane, the little braid, muscular toy body in a fitted black athletic singlet with white trim and lightning, a black tail and black hoof shoes. Feet dangle. Rounded designer vinyl figure with delicately sculpted highlights, soft warm key light on face lit also by a cool monitor, restrained blue and violet edge light from the gaming room. Show the entire character and entire matching ergonomic chair with armrests and five caster wheels together in one cutout. No desk, NO computer, NO surrounding room, no border, no symbols or lettering, no ground shadow. True transparent background, portrait canvas, crisp complete silhouette with tight clear margins, no cropping of hair ears or wheels.

### 电脑前背影和显示器

内置 ImageGen 以墨驰背影和前一版坐姿为参考，输出透明的[背对镜头坐姿](mochi-desk.png)。这张朝右的版本仅作为下一次调向的参考。机箱、显示器和桌子都留在小屋背景，人物帧只含墨驰和椅子。使用的提示如下。

```text
Create exactly one original transparent PNG game sprite depicting the referenced team's Lymma pony mascot, seated with their BACK TO THE VIEWER at an implied computer desk that is outside this cutout. The first reference is the exact straight BACK VIEW of this character and defines their identity, short black braid down the back of the head, hair, real silhouette, peach arms, horse ears, black uniform with white piping and tail. The SECOND reference is just for proportions of this character sitting in a chair, ignore its side view and lighting. CAMERA: directly behind and slightly above him, looking down about 20 degrees. His body and back face away from the camera and he leans slightly forward to look at a monitor beyond him, about 15 degrees toward the right side of the image. We see the BACK of his head, braid, BOTH ears, BOTH shoulders and back, a tiny amount of his right cheek at most. No visible eyes, brows or nose. No looking at us. He wears compact matte charcoal over-ear headphones with subtle warm brass trim below ears. He is sitting on a beautifully made, compact charcoal ergonomic computer chair with a LOW curved upholstered backrest, walnut side detail, low back lets us see the character's shoulder blades and iconic white vertical uniform stripes on the sides, and 5 caster wheels. One horse tail arcs out at the left side of the chair. His bent elbows just visible on both sides and forearms reach forward toward a keyboard out of view, no handheld device, no gamepad. Muted warm natural daylight from upper left, soft occlusion shadows, sculpted tactile satin materials, beautifully smooth chibi proportions, no neon no LEDs, no colored rim light. Isolated character and chair together in one complete compact cutout, head quite big. All ear tips, arm rests and wheels are visible, no cropping. Fully TRANSPARENT background, NO desk, NO monitor, NO floor, NO surrounding furniture, no letters, no logos, no cast shadow outside the cutout.
```

[屏幕图](../mochi-arena.png)单独生成，在房间母版内贴到屏幕上。画面中的角色、场景与道具均为虚构。

```text
Landscape 16:9 image, full bleed. Original stylized console videogame screenshot for a very small 3D desk monitor in an indie simulation. First person perspective of a playful competitive sci-fi laser tag shooter in an outdoor training arena. One very distinctive chunky, foreshortened BLACK AND ORANGE TOY PULSE BLASTER with a small top sight and white diagonal stripe gripped in black gloves extends prominently from the bottom right corner, pointing toward screen center; it should be HUGE AND LEGIBLE, covering the lower-right third. Bright simple white plus-shaped aiming reticle in the center with a small gap in the center and dark contrast edge, very visible. One small orange cartoon training robot target at middle distance a little left of center. Stylized chunky beveled cover boxes in foreground left, sandy ocher walls flanking a central arch with a sunlit opening. Beautiful clear warm sunshine, open blue sky occupying a quarter, a few soft clouds, distant teal mountains. Use broad readable blocks of color, clear bold silhouettes, dynamic perspective and 3D shaded game quality with ambient occlusion. Minimal game HUD with just 3 short cream health bars bottom left. The small display in the project is only ~100px wide so graphic simplicity is crucial. No words, no logos, no neon, no blood, no human figures, no visible border, no screen, no desk or physical surroundings. Just the actual fictional game's screen content.
```

### 电脑桌沿墙摆放后的坐姿

以上一张背影为素材，按新桌面角度重绘[向左前方伸手的背影](mochi-desk-left.png)。手部落点参考键盘与鼠标，椅子底座对齐脚轮。源图为 992 × 1586，透明轮廓上、下边界约为 18 与 1577，椅轴横坐标约为 552。以此为中心等比放入应用的 528 × 768 画布。生成提示如下。

```text
Create ONE new transparent PNG sprite for this same original Lymma horse mascot, in a revised seated pose on this exact beautiful low-backed, brass and walnut, charcoal swivel chair, soft textured clay-like 3D game render. The reference is the same character in an OLD pose facing slightly RIGHT. The new pose MUST be facing away from the camera towards the UPPER LEFT CORNER of the screen instead. Rotate the whole chair, head and body together so the horse looks to OUR LEFT at an invisible computer monitor slightly above-left of his head, about 35 to 40 degrees to the left of straight away. CAMERA from above, looking down 30 degrees at his back. Very clear three quarter BACK view, iconic black braid is visible slightly to the RIGHT of the centerline of his head, both peach horse ears and black over-ear headphones with warm brass trim visible, and a sliver of peach cheek on the LEFT. We see mainly the back of the head, NOT a profile or front, NO visible eye. The pony's single black tail curves to our RIGHT out of the low chair back. Lean forward, reaching both muscular arms diagonally forward toward the UPPER LEFT to place small dark gloved hands on an INVISIBLE keyboard and mouse which are DIRECTLY IN FRONT of him. In this image the leftmost hand should extend noticeably past the left edge of his head silhouette about halfway up the image (at shoulder height) as it reaches forward on the invisible desk. The far arm will be more occluded. Keep exactly the same short chibi proportions and big head, same black singlet with white side piping, black braid and ears. Preserve the soft light coming from the upper left, very smooth studio ambient occlusion, tactile dense materials. Keep one isolated complete character seated in the chair, 5 discrete caster wheels, nothing else. Give a small amount of transparent padding, keep full silhouette and all wheels and ears inside canvas with no cropping. Absolutely NO desk, NO keyboard or mouse, no controller, no monitor, NO room, NO text, NO colored rim light or glows or cast shadow outside the cutout. Pure transparent background.
```

## 八向行走补帧

沿用上面左右横向的 4 帧。内置 ImageGen 参照同一形象的透明八向图绘制以下 6 张母版，逐帧检查后选出 12 个新姿势。步幅草稿留作再生成参考，不进入应用。用 Core Graphics 按下表分格，在透明度超过 32/255 的轮廓外保留余量，以头部和躯干为轴，脚底对齐 98% 高度，等比放入 432 × 576 透明画布。直行图在第 675 行切开，避免下一行的头发进入正面图。所有原画和提示仅用于制作。打包的角色帧位于 Photography.xcassets，可对照[正面第一步](../../../../apps/ios/Resources/Photography.xcassets/lymma-mochi-step-front.imageset/lymma-mochi-step-front.png)。

表中按行优先编号，从 1 开始。步相由[地面路程](../../../../apps/ios/Features/Today/MochiRoom/RoomWalk.swift)驱动，收腿沿用同一朝向的站立图。

| 行走方向 | step | stride |
| --- | --- | --- |
| 正面 | straight 1 | stride 1 |
| 背面 | straight 4 | partner 4 |
| 左前 | toward 2 | partner 2 |
| 右前 | partner 3 | toward 4 |
| 左后 | away 1 | stride 2 |
| 右后 | stride 3 | away 3 |

### [正面与背面](mochi-walk-straight.png)

参考图为角色目录内的 front、back。

```text
A production-ready transparent PNG animation sprite sheet for the team's ORIGINAL Lymma pony mascot. Precisely FOUR isolated full-body renders in an invisible TWO by TWO grid, equal quadrants, no separators. Each horizontal row is a WALK CYCLE with two OPPOSITE CONTACT poses half a gait cycle apart for the same direction. MATCH the two references exactly in character, framing, colors, proportions, hair, black outfit white trim, peach skin tone, black rounded mitten hooves and feet. Change ONLY the arm and leg positions for real natural brisk walking steps. Alternating crossed arm-leg swing, obvious separated legs, slight lifted heel, opposite foot planted, NOT running. The head is held stable, erect calm upper body, keep head proportions identical to references and fixed between poses. Top two poses are identical strictly straight ON front view of mascot walking TOWARD the viewer; keep head straight on smiling naturally as referenced. Bottom two poses are identical straight from BEHIND of him walking AWAY FROM the viewer, black hair braid centered, back, tail, absolutely NO face. LEFT column: leg on screen LEFT is taking a step FORWARD, arm on screen RIGHT swings forward. RIGHT column: opposite — leg on screen RIGHT now stepping FORWARD, arm on screen LEFT swings forward. On each back view the shoe sole on the trailing foot is fully visible from the back, LEFT or RIGHT alternately. Front view alternates foreshortened extended legs and slightly lifted knees, don't turn the head. Do not use duplicated poses. Same vertical scale for all four ponies: ear tips, torso centers, feet line up horizontally in each row. The entire character including tail, ears, legs and both feet must fit inside its quadrant with continuous transparent gutters. No cropping. Portrait aspect ratio 4:5. Polished sculpted satin 3D game art, soft warm upper-left studio lighting and contact shading as in references. Completely transparent background, no ground or cast shadows, no scenery, letters, captions or motion lines.
```

### [斜后方](mochi-walk-away.png)

参考图为角色目录内的 left135、right135。

```text
A production-ready transparent PNG animation sprite sheet for the team's ORIGINAL Lymma pony mascot. Precisely FOUR isolated full-body renders in an invisible TWO by TWO grid, equal quadrants, no separators. Each horizontal row is a WALK CYCLE with two OPPOSITE CONTACT poses half a gait cycle apart for the same direction. MATCH the two references exactly in character, framing, colors, proportions, hair, black outfit white trim, peach skin tone, black rounded mitten hooves and feet. Change ONLY the arm and leg positions for real natural brisk walking steps. Alternating crossed arm-leg swing, obvious separated legs, slight lifted heel, opposite foot planted, NOT running. The head is held stable, erect calm upper body, keep head proportions identical to references and fixed between poses. Both rows are BACK views, walking into the distance. Top row is the three-quarter BACK walking diagonally AWAY to the UPPER LEFT like reference 1, braid visible on the right of the back of the head. Bottom row is three-quarter BACK walking diagonally AWAY to the UPPER RIGHT like reference 2. For both rows only a tiny cheek sliver, NO eyes, we see the braid, the back and the black horse tail. Left column: nearest leg to the viewer trails behind with its sole visible, near arm swings forward toward direction of travel. Right column: nearest leg now reaches forward in direction of travel, opposite heel lifted with sole visible on far leg; near arm swings backwards. All four different poses. Same vertical scale for all four ponies: ear tips, torso centers, feet line up horizontally in each row. The entire character including tail, ears, legs and both feet must fit inside its quadrant with continuous transparent gutters. No cropping. Portrait aspect ratio 4:5. Polished sculpted satin 3D game art, soft warm upper-left studio lighting and contact shading as in references. Completely transparent background, no ground or cast shadows, no scenery, letters, captions or motion lines.
```

### [斜前方](mochi-walk-toward.png)

参考图为角色目录内的 left45、right45。

```text
A production-ready transparent PNG animation sprite sheet for the team's ORIGINAL Lymma pony mascot. Precisely FOUR isolated full-body renders in an invisible TWO by TWO grid, equal quadrants, no separators. Each horizontal row is a WALK CYCLE with two OPPOSITE CONTACT poses half a gait cycle apart for the same direction. MATCH the two references exactly in character, framing, colors, proportions, hair, black outfit white trim, peach skin tone, black rounded mitten hooves and feet. Change ONLY the arm and leg positions for real natural brisk walking steps. Alternating crossed arm-leg swing, obvious separated legs, slight lifted heel, opposite foot planted, NOT running. The head is held stable, erect calm upper body, keep head proportions identical to references and fixed between poses. Both rows are three-quarter FRONT views walking TOWARDS us. Top pair walks diagonally towards the bottom LEFT, with nose pointing LEFT like reference 1. Bottom pair walks toward the bottom RIGHT with nose pointing RIGHT like reference 2. In each row the left column has the arm nearest the viewer swinging FORWARD and the leg nearest us trailing back, the right column the arm nearest the viewer swinging BACK and the leg nearest us extended and stepping forward. Nose pointing the same direction in both poses within each row. Keep the two blush stripes and small confident grin, keep costume chest bolt in correct place. Same vertical scale for all four ponies: ear tips, torso centers, feet line up horizontally in each row. The entire character including tail, ears, legs and both feet must fit inside its quadrant with continuous transparent gutters. No cropping. Portrait aspect ratio 4:5. Polished sculpted satin 3D game art, soft warm upper-left studio lighting and contact shading as in references. Completely transparent background, no ground or cast shadows, no scenery, letters, captions or motion lines.
```

### [对侧支撑](mochi-walk-partner.png)

参考图为角色目录内的 front、left45、right45、back、left135。

```text
Create exactly SIX isolated sprites in a three-column two-row transparent sheet. Each is an alternate gait keyframe of our SAME original Lymma sports pony. Use the five standing references in their exact reading order. The last sixth pose is the opposite direction of the fifth. Full bodies, equal empty margins, transparent background, no ground, no shadows beneath them. Do not crop hooves or ears. Preserve their exact heads, expression, hair part, braid, skin, eyes, dark sportswear, proportions, soft lighting and satin 3D sculpted finish. Arms swing and one leg strides forward with the OTHER leg behind; follow the pose constraints for each sprite closely. This is the missing half of a walk cycle. Pay special attention to which foot is forward.
TOP ROW:
1) FRONT VIEW walking directly toward viewer. From viewer perspective the foot on the LEFT OF THE IMAGE is nearest and lowest, the right foot is behind. The hand on the RIGHT reaches toward camera.
2) Left three-quarter FRONT, nose points left. His leg CLOSER to camera is BEHIND and bent with black foot kicked BACK toward screen right, lead leg is the distant one. The closest hand swings in FRONT of his chest, his far hand is behind.
3) Right three-quarter FRONT, nose right, closest leg is TRAILING dangling behind at screen left next to the tail. Nearest fist in front of chest. Other leg in front.
BOTTOM ROW:
4) BACK VIEW walking directly away, showing the sole of the LEFT shoe on the left of the picture closest to viewer. The right foot is planted farther. Black braid.
5) REAR three-quarter, going away upper LEFT, show braid on back of head. The leg closest to viewer reaches forward LEFT in a big step, near hand swings BACK and right, far foot far behind. No face.
6) REAR three-quarter, going away upper RIGHT. Closest leg reaching forward RIGHT in a big step, near hand swings BACK and left toward viewer, far foot far behind. Braid. No face.
Keep each character in the middle of its own cell of an invisible 3x2 grid. Landscape sheet, 6 full bodies, no extras, no lines or writing.
```

### [步幅草稿](mochi-walk-march.png)

参考图为角色目录内的 front、left135、right135。

```text
3D mascot sprite sheet, landscape wide format. Render these three original pony characters in their reference poses, but perform this very specific opposite leg motion. THREE full bodies side by side (one row).
Leftmost character is viewed from the front straight on like reference 1, except the knee on THE LEFT SIDE OF THE PICTURE is lifted high ALMOST UP TO THE WAIST, as if marching. His shoe on screen left shows the sole, bent lower leg, his foot on the RIGHT is planted underneath. His mitten on the RIGHT is reached toward camera, glove on screen left behind body. The pose is a right knee march (his anatomical right, viewer's LEFT).
Middle character from reference 2 keeps exact rear diagonal view, walking off towards the top left of the picture. The two parallel white stripes down his side must flow DIAGONALLY DOWN AND LEFT onto his thigh which is stepping FAR FORWARD toward screen left. From the bottom of these stripes, his NEAR leg extends diagonally LEFT. The other leg goes behind to the right. Swing the hand on the left of the image BACK toward camera. Show his braid, no face.
Rightmost character from reference 3 keeps exact rear view and points upper right. The two white stripes on side of his shorts run DIAGONALLY DOWN AND RIGHT along his lifted near thigh that reaches forward RIGHT. That leg stretches out toward the right, leaving the far dark leg and its black sole behind on the left under his tail. Swing the nearer hand on the right of the image BACK toward camera. Show his braid, no face.
These are always the same athletic 3D miniature pony, matching the hair style and parting, face, skin shade, details, singlet, black hands and hooves, proportions and studio light of each reference faithfully. All the same height. THREE full bodies, generous space between. Transparent PNG background. No floor, no shadows, no text, NOTHING else.
```

### [短步与摆臂校正](mochi-walk-stride.png)

参考图为上一步的步幅草稿。

```text
Edit this transparent three-sprite sheet of the original Lymma pony. Maintain the exact same three angles, hair, facial features, satin soft light, athletic outfit, and full-body scale. IMPORTANT: REVERSE which ARM is forward IN ALL THREE poses. Natural, relaxed walking with the OPPOSITE arm swinging forward from the lead leg. Both elbows almost straight, low gentle fists. Never a punch or kick. Preserve the exact diagonal directions and which leg is in front of each, but reduce the stride and the raised knee into a gentle short casual walking step.
LEFT character: currently his glove on image LEFT and his knee on image LEFT are too high. Lower BOTH gently. His foot on the LEFT edge is still FORWARD but near the ground, reaching below him. Bring his OTHER fist, the one on the image RIGHT toward us, just in front of his waist. Swing left-edge hand backwards. Straight front view.
MIDDLE character walking away to upper LEFT. Keep the two stripes on shorts pointing to lower LEFT. Arm on SCREEN LEFT goes BACK towards the viewer and completely overlaps the visible white stripe of the singlet with his hand hanging in front of his hip next to the tail, the other arm mostly hidden on the far side of the body. The near leg goes forward screen LEFT, the far leg trails with the visible sole screen RIGHT.
RIGHT character walking away to upper RIGHT. Keep the two stripes on his shorts pointing to lower RIGHT. Arm on screen RIGHT goes BACK toward viewer, overlapping the visible white stripe of the singlet with his hand hanging in front of his hip next to tail, other arm mostly hidden on far side of the body. The near leg goes forward screen RIGHT, the far leg trails with visible sole screen LEFT.
The NEAREST arm in BOTH rear views should be in the SAME bent-back position, hand low in front of the TAIL. Give all three sprites generous empty space and COMPLETE silhouttes, no cropping, no shadow, transparent. 3 objects, 1 row.
```
