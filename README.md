# Grafun

**从湖边起飞，直到看见地球的弧线。**

[下载 Grafun Alpha 0.4.3.2](https://github.com/WuTongFunnel/Grafun/releases/download/Grafun_Alpha_0.4.3.2/Grafun_Alpha_0.4.3.2.zip)　·　[安装方法](#安装)　·　[最新版本](https://github.com/WuTongFunnel/Grafun/releases/latest)　·　[版本历程](https://github.com/WuTongFunnel/Grafun/releases)

![低斜的阳光穿过树冠，在湖岸的雾里投下长长的光束](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-1342.png)

Grafun 是 WuTongFunnel 为 Minecraft Java 版开发的 Iris 光影包。你可以在湖边看阳光从方块之间穿过，也可以展开鞘翅，一路飞到大气层之外，回头看那片湖所在的星球。

以下八张游戏实拍选自 Grafun 不同开发阶段。点击大图可查看原始 PNG，画面随版本与设置而异。

## 雾里的距离

![淡紫色的冰面尽头，两座冰塔迎着低垂的太阳](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-421.png)

在冰面上，远岸几乎和天空融为一体。换到高处看，林间的雾把一整片森林分成了许多层，近处甚至能分辨出一棵棵樱花树。

![金色薄雾漫过起伏的森林，近处的樱花树伸出山脊](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-1233.png)

Grafun 可以分别调整局部雾和空气雾的采样精度。拍摄这样的远景时，试着让太阳藏到山脊背后，看看光线能穿过几层山谷。

## 越过水面

![从深蓝色的海底仰望游过阳光的鱼群](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-1916.png)

潜到鱼群下方，抬头看水面。游回岸边，把视线放低到几乎贴着浪尖，同一片水就能映出整片晚霞。

![橙红色的云霞映在海面上，倒影随近处的波纹散开](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-2015.png)

水面的起伏、倒影和水底焦散共用一套波浪数据。在 **光照与阴影 → 水面设置** 中，可以分别调整折射、焦散和水面高度偏移。

## 当银河落在雪地上

![紫蓝色银河横跨雪原，冰面映出星河](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-218.png)

拍夜景时，试着在画面里留一片雪地。固定机位，切换白平衡，观察星光下的雪从冷蓝变成什么颜色。

- **曝光与适应**　可调整曝光补偿、高光压缩和色调映射，选择 Filmic、AgX 或 ACES。
- **后期处理 → 白平衡**　可选余弦加权、白点法、灰度世界或虚拟白卡。虚拟白卡根据相机附近的照明估算白色。

## 飞出大气层

![展开鞘翅的玩家飞越蓝色地球边缘](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-1578.png)

想自己拍到这样的画面，可以在创造模式里试试这条路线。

1. 在 **天空与太阳** 中把 **地球半径缩放** 设为 `1000`。此时地球半径约为 6,371 格，大气层厚度约为 100 格。
2. 从海平面向上飞，越过大气层后继续升高，低头看向地球，直到整个圆盘进入画面。
3. 将视线移向昼夜交界处，等太阳从地球边缘露出来。

![太阳从暗红色的行星弧光边缘露出](https://raw.githubusercontent.com/WuTongFunnel/Grafun/041ace0f608d6b3083614c592d5c2e46b3ca9d91/landscapes/vista-575.png)

**高级 → 星光大气散射** 让星光也参与大气照明。计算时会排除被地球遮住的方向，并考虑星光沿途的衰减。气辉与星光散射可以独立开关。

## 安装

1. 为 Minecraft Java 版安装与游戏版本匹配的 [Iris](https://www.irisshaders.dev/)。
2. 在 [最新发布页](https://github.com/WuTongFunnel/Grafun/releases/latest) 下载文件名以 `Grafun_Alpha_` 开头的光影包 ZIP。GitHub 自动生成的 `Source code` 是源码归档。
3. 在游戏的视频设置中打开光影包菜单，点击「打开光影包文件夹」，将 ZIP 直接放入该目录。
4. 返回菜单，选择 Grafun 并应用。

当前光影包需要计算着色器和自定义图像支持。

## 实验性功能

| 功能 | 设置位置 | 可以尝试的效果 |
| --- | --- | --- |
| 体素光线追踪 | 光照与阴影 → 体素光线追踪 | 观察洞口的间接光照、树冠下的天空光遮挡和屏幕外物体的反射。 |
| 体积云 | 天空与太阳 → 云层设置 | 在低角度阳光下观察云层自阴影，调整云量、高度、厚度和风速。 |

这两项功能可能增加显卡负载，也可能出现渲染或兼容性问题。建议一次开启一项。若帧率下降，可以先减少追踪光线数量、缩短追踪距离或降低云层步进精度。

遇到问题时，欢迎在 [Issues](https://github.com/WuTongFunnel/Grafun/issues) 附上游戏版本、Iris 版本、显卡型号、光影设置和截图。
## 许可证 / License

Grafun 的原创源码采用 [MIT License](LICENSE)，Copyright (c) 2026-2027 WuTongFunnel。

第三方代码及组件保留各自的版权和许可证声明。例如 AgX GLSL 实现的授权见 [AGX_LICENSE.txt](shaders/lib/AGX_LICENSE.txt)。第三方贴图、图像、光谱测量数据及其他外部素材不因本仓库的 MIT 授权而改变其原有授权条件；请遵循素材原作者的授权与署名要求，未明确授权的素材不得视为 MIT 授权。

The MIT license applies to Grafun's original source code. Third-party code, textures, images and datasets remain subject to their respective licenses and attribution requirements. No additional rights are granted for third-party materials of unverified provenance.
