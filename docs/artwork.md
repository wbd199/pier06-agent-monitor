# 工作室美术与角色

![工作室中九种模型的角色](images/Pier06-Crew.png)

## 场景素材

| 文件 | 用途 |
| --- | --- |
| [海岛原画](../Artwork/Concepts/Studio.png)、[九区布局](../Artwork/Concepts/Layout.png)、[角色原画](../Artwork/Concepts/Characters.png) | 场景视角、家具布局和角色默认造型的设计参考 |
| [Reference.png](../Artwork/Runtime/Reference.png) | 构建时用于合成工作室背景，运行时从中提取 Gemini 在茶水间捧杯的姿势 |
| [AppIcon.png](../Artwork/Runtime/AppIcon.png) | 白龙与码头木牌特写，构建时生成各尺寸的应用图标。菜单栏图标沿用码头木牌上的锚 |
| [Island.png](../Artwork/Runtime/Island.png) 和 [Joinery.png](../Artwork/Runtime/Joinery.png) | 空场景与木质桌牌、码头前梁。打包时合成为 [StudioDay.png](images/Pier06-Background.png) |
| [PearlPoses.png](../Artwork/Runtime/PearlPoses.png) | GPT 的四个独立工位特写 |
| [DeskProps.png](../Artwork/Runtime/DeskProps.png) | 模型娘共用的手势、鼠标和杯子。载入时缩至 192 × 128 像素，袖口随服装配色 |

[打包脚本](../Scripts/package.sh)只读取 [Artwork/Runtime](../Artwork/Runtime/) 中的美术资源。构建使用现成 PNG，无需重新生成图像或下载第三方参考图。

## 模型与造型

在「设置 → 模型与角色」中选择「模型娘」或「[猫猫](#猫猫)」。风格切换后，工位和装扮编号保持不变。

### 模型娘

[ModelFamily](../Sources/Pier06Core/Model/Agent.swift) 根据会话中的实际模型选择角色，桌牌字母表示客户端。例如，Antigravity 中的 GPT 会话使用白龙造型，桌牌仍为 A。无法识别模型时，使用客户端的默认造型。未指定默认造型的客户端使用海绿色水手服角色。

| 模型 | 动作图集 | 参考图 | 造型特征 |
| --- | --- | --- | --- |
| GPT | [工位](../Artwork/Runtime/PearlDesk.png) · [全身](../Artwork/Runtime/PearlWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-04.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/openai/turnaround-v1.png) | 银白弯发、白色龙角、结饰与龙翼 |
| Gemini | [工位](../Artwork/Runtime/IrisDesk.png) · [全身](../Artwork/Runtime/IrisWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-02.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/gemini/turnaround-v2.png) | 蓝紫发、猫耳、粉金异瞳与四角星 |
| Claude | [工位](../Artwork/Runtime/ClaudeDesk.png) · [全身](../Artwork/Runtime/ClaudeWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-03.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/claude/turnaround-v1.png) | 橙色长发、日芒花饰与书卷 |
| DeepSeek | [工位](../Artwork/Runtime/DeepSeekDesk.png) · [全身](../Artwork/Runtime/DeepSeekWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-01.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/deepseek/turnaround-v1.png) | 蓝发、鲸尾与白围裙 |
| Kimi | [工位](../Artwork/Runtime/KimiDesk.png) · [全身](../Artwork/Runtime/KimiWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-07.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/kimi/turnaround-v2.png) | 浅银发、弯月发饰与深蓝裙 |
| Qwen 千问 | [工位](../Artwork/Runtime/QwenDesk.png) · [全身](../Artwork/Runtime/QwenWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-09.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/qwen/turnaround-v2.png) | 蓝发、发辫与折扇 |
| GLM | [工位](../Artwork/Runtime/GLMDesk.png) · [全身](../Artwork/Runtime/GLMWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-06.webp) · [SelinLee](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/public/generated/super-chibi-v1/glm/turnaround-v1.png) | 深色长发、黑白服饰与眼罩 |
| Grok | [工位](../Artwork/Runtime/GrokDesk.png) · [全身](../Artwork/Runtime/GrokWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-05.webp) | 金色双马尾、黑色头饰与长柄斧 |
| MiniMax | [工位](../Artwork/Runtime/MiniMaxDesk.png) · [全身](../Artwork/Runtime/MiniMaxWalk.png) | [JerryZRic](https://github.com/TreapGoGo/deepseek-whale-girl/blob/main/site/assets/gallery/submissions/issue-36-08.webp) | 珊瑚红发、白色贝雷帽与海螺 |
| 通用角色 | [工位](../Artwork/Runtime/StudioDesk.png) · [全身](../Artwork/Runtime/StudioWalk.png) | 工作室原创 | 海绿色水手服 |

[装扮分配](../Sources/Pier06Core/Model/Seating.swift)覆盖在座、等座和临时协作的成员。同一模型保留一位默认造型，其余成员通过同色系的服装和配饰区分。离座期间保留装扮，再次进场时优先使用上次的搭配。每种模型有 24 套组合，全部用完后可以复用非默认装扮。

[GPT 的 24 套装扮](images/Pier06-Pearl-Outfits.png)共用银白发色，通过耳罩、镜框、丝带和宝石区分。正面发根位于龙角之间，侧面发根在眼睛上方的刘海分缝处，发梢向脑后弯。

### 图集与动作帧

每位模型娘有两张透明图集，按从左到右、从上到下排列，每张四列三行。[SpriteLayout](../Sources/Pier06/Characters/SpriteLayout.swift) 用原图坐标记录每个动作的可见范围。各帧保留独立边界，避免角、尾巴或发饰被裁掉。

| 行 | 工位图集 `Desk` | 全身图集 `Walk` |
| --- | --- | --- |
| 1 | 打字、抬左手、抬右手、眨眼 | 连续四帧侧面步行 |
| 2 | 托腮、捧脸、戴眼罩休息、趴桌休息 | 背身操作、捧杯、阅读、伸展 |
| 3 | 庆祝、沮丧、侧头、戴耳机 | 讲解、操作设备、跑步、站立 |

[角色素材](../Sources/Pier06/Characters/CharacterArt.swift)按模型加载工位和全身图集，另外保留 GPT 的四张工位特写和 Gemini 的捧杯姿势。[工位动作](../Sources/Pier06/Characters/DeskActions.swift)根据任务状态选择姿势。喝水、伸懒腰、揉眼睛和挠头共用手势素材，屏幕始终固定在桌上。

![GPT 和 Gemini 的十二种工位动作](images/Pier06-DeskActions.png)

增加角色时，在 [Role 和 ModelFamily](../Sources/Pier06Core/Model/Agent.swift) 中登记映射，在 [SpriteLayout](../Sources/Pier06/Characters/SpriteLayout.swift) 中填写帧坐标，并将文件名加入[打包脚本](../Scripts/package.sh)。[角色绘制](../Sources/Pier06/Characters/Characters.swift)和[区域动作](../Sources/Pier06/Characters/Activities.swift)负责工位姿势、持物、配饰及转向。

### 猫猫

[九种猫的设定图](../Artwork/Concepts/Cats.png)中，每个模型对应一个品种。设置页和在空地停留时使用[透明全身像](../Artwork/Runtime/CatPortraits.png)。同一模型的第一位成员保留原版毛色，其余成员用耳尖、额头、脸颊等部位的花纹区分。每种猫有 24 个装扮编号，全部用完后会复用非原版的花纹。

![每行依次是一个模型的猫猫全身像、原版工位特写和五种花纹](images/Pier06-Cats.png)

| 模型 | 品种与动作图集 | 外形特征 |
| --- | --- | --- |
| GPT | [考曼尼猫](../Artwork/Runtime/KhaoManeeCat.png) | 银白短毛、粉耳、细卷尾 |
| Gemini | [布偶猫](../Artwork/Runtime/RagdollCat.png) | 蓝紫长毛、异色眼、蓬松的大尾巴 |
| Claude | [孟加拉猫](../Artwork/Runtime/BengalCat.png) | 杏橘底色、玫瑰斑、环纹尾巴 |
| DeepSeek | [俄罗斯蓝猫](../Artwork/Runtime/RussianBlueCat.png) | 蓝灰短毛、浅蓝下巴、细长的尾巴 |
| Kimi | [暹罗猫](../Artwork/Runtime/SiameseCat.png) | 奶油底色、深色面罩和爪子 |
| Qwen | [苏格兰折耳猫](../Artwork/Runtime/ScottishFoldCat.png) | 淡紫虎斑、垂耳、白胸口 |
| GLM | [日本短尾猫](../Artwork/Runtime/BobtailCat.png) | 黑白燕尾服、白色短尾球 |
| Grok | [塞尔凯克卷毛猫](../Artwork/Runtime/SelkirkCat.png) | 香槟色卷毛、深色斑块、蓬松脸颊 |
| MiniMax | [德文卷毛猫](../Artwork/Runtime/DevonCat.png) | 珊瑚粉、外展大耳、白尾尖 |

找不到对应模型和客户端默认角色时，工作室会用海绿色的短毛猫。每种猫的动作图集包含 30 帧，[帧坐标](../Sources/Pier06/Characters/CatLayout.swift)按原图从左到右、从上到下排列。[图集按需解码](../Sources/Pier06/Characters/CatSprites.swift)，[花纹](../Sources/Pier06/Characters/CatCoat.swift)跟随头部位置和朝向。九种猫共用[动作规则](../Sources/Pier06/Characters/CatPoses.swift)。

猫猫在工位上打字、操作鼠标、阅读、思考或等待，偶尔喝水、伸懒腰、揉眼睛或挠头。走动和跑步时四脚着地，在空地交流时坐下歪头、抬爪。开会、看书、玩街机和钓鱼时会坐起或站起使用道具。

## 作品出处

场景和角色动作图集使用图像生成工具制作。GPT、Gemini、Claude、DeepSeek、Kimi、Qwen 和 GLM 的造型参考了 [SelinLee 基于社区角色制作的三视图](https://github.com/SelinLee/ai-moe-atlas/blob/a3b0e05ddfb54d91961ee7f3c8ad57578a5332e1/README.md)，Grok 与 MiniMax 参考了 JerryZRic 的社区设定图。上表列出相关作品及其来源。

- [JerryZRic 的九张设定图](https://github.com/TreapGoGo/deepseek-whale-girl/issues/36)由社区画廊收录。作者说明采用鲸鱼娘开源资产库的设定图框架，其他角色主要参考 ZipZipPipe 的[《大 AI 和小 AI 们》](https://www.bilibili.com/video/BV1tE9XBbErS/)。
- [SelinLee 的图鉴](https://selinlee.github.io/ai-moe-atlas/zh/chibi/)将 GPT、Gemini、Claude、Kimi 和 Qwen 的社区设计署名为 ZipZipPipe。DeepSeek 的角色原型署名为上善无形，二创设计署名为 ZipZipPipe，该版标注 [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)。图鉴尚未确认 GLM 狐娘这一版的设计出处和使用条件。

下表列出 GPT 和 Gemini 的其他参考作品。

| 作品 | GPT | Gemini |
| --- | --- | --- |
| [ApprenTice · Q 版立绘](https://github.com/HABAI182/ai-girls-atlas/blob/main/THIRD_PARTY_NOTICES.md) | [原图](https://github.com/HABAI182/ai-girls-atlas/blob/main/assets/apprentice/gpt/apprentice-chatgpt-chibi.png) | [原图](https://github.com/HABAI182/ai-girls-atlas/blob/main/assets/apprentice/gemini/apprentice-gemini-chibi.png) |
| [ZipZipPipe · 视频截帧](https://www.bilibili.com/video/BV1tE9XBbErS/) | [截帧](https://github.com/HABAI182/ai-girls-atlas/blob/main/assets/zipzippipe/gpt/video-frame-zipzippipe-BV1tE9XBbErS-23s.png) | [截帧](https://github.com/HABAI182/ai-girls-atlas/blob/main/assets/zipzippipe/gemini/video-frame-zipzippipe-BV1tE9XBbErS-11s.png) |

ApprenTice 的两张衍生图采用 [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)，详见[图集署名记录](https://github.com/HABAI182/ai-girls-atlas/blob/main/THIRD_PARTY_NOTICES.md)。其他参考作品的使用条件见各自的发布说明。
