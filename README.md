# Grafun

**从脚下的水波，到大气层之外的银河。**

[下载最新光影包](https://github.com/WuTongFunnel/Grafun/releases/latest) · [安装方法](#安装) · [版本历程](https://github.com/WuTongFunnel/Grafun/releases) · [反馈问题](https://github.com/WuTongFunnel/Grafun/issues)

![夕阳穿过雪岸上的树梢，云层和海面同时染上金色](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-0.jpg)

Grafun 是 WuTongFunnel 为 Minecraft Java 版开发的 Iris 光影包。它把地表、水体和天空放在同一个行星尺度的光照系统里。

试着在海边等一次日落。先看太阳的倒影被波浪切成一条条亮线，再潜到水下，看光斑在沙地上游动。等天黑后飞向高空，刚才那条笔直的海平线会慢慢弯成一道弧，银河从地球边缘升起。

## 一场日落，两种倒影

| ![晚霞铺满海面](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-51.jpg) | ![转向岸边，树林倒映在浅水里](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-54.jpg) |
|:---:|:---:|
| 晚霞铺满海面 | 转向岸边，树林倒映在浅水里 |

靠近岸边时，水面会追踪画面里的树木和建筑。视线移向远海，Grafun 会用海洋视图查找表（Ocean View LUT）计算反射方向上的大气散射。太阳贴近海平线时，试着把视角降到水面附近，观察倒影如何随波浪拉长。

| ![斜阳照亮岛上的岩壁](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-46.jpg) | ![低视角下的碎金色波纹](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-56.jpg) |
|:---:|:---:|
| 斜阳照亮岛上的岩壁 | 低视角下的碎金色波纹 |

## 潜到水面以下

![从沙岸俯视清澈的浅海，水面折射与水底焦散交叠](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-81.jpg)

水面起伏、反射方向和水底光斑共用一套预烘焙波浪数据。俯视浅滩时能看见水底方块的边缘随波浪弯曲。潜下去再抬头，光束会穿过头顶的水面。

| ![水底的焦散纹路](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-79.jpg) | ![穿过水草的阳光](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-95.jpg) |
|:---:|:---:|
| 水底的焦散纹路 | 穿过水草的阳光 |

**光照与阴影 → 水面设置** · 可以分别调整水面高度偏移、折射和焦散。关闭高度偏移后，水面几何保持平整，仍可保留波纹的光照细节。

## 从林下到城市

| ![草原上透过树冠的日光](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-17.jpg) | ![密林中的明暗交界](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-26.jpg) |
|:---:|:---:|
| 草原上透过树冠的日光 | 密林中的明暗交界 |

走出树荫时，自动曝光会逐渐适应明亮的天空。自动白平衡则负责颜色。比如在夕阳下，余弦加权模式更看重画面中央的颜色，虚拟白卡会根据相机附近的照明估算白色。固定视角切换两种模式，就能看出它们保留了多少暖色。

| ![岸边树影与透亮的河水](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-84.jpg) | ![城市水岸的逆光剪影](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-72.jpg) |
|:---:|:---:|
| 岸边树影与透亮的河水 | 城市水岸的逆光剪影 |

**曝光与适应** · 调整曝光补偿、高光压缩和色调映射，可选 Filmic、AgX 或 ACES。  
**后期处理 → 白平衡** · 可选余弦加权、白点法、灰度世界或虚拟白卡。

## 日落之后，星光也参与照明

![海岸灯火上方的银河与星空](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-4.jpg)

夜空中的星点和照亮大气的星光分别采样。开启星光大气散射后，Grafun 会在大气中的采样点判断哪些方向被地球遮挡，再计算星光沿途的衰减。于是，即使朝同一个方向看，地表和高空也会呈现不同的夜色。

| ![银河尘带的细节](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-13.jpg) | ![地球边缘的一线绿色气辉](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-7.jpg) |
|:---:|:---:|
| 银河尘带的细节 | 地球边缘的一线绿色气辉 |

**高级 → 星光大气散射** · 在远离灯火的海岸观察银河，再看向地平线。气辉可以在 **天空与太阳** 中独立控制。

## 飞出大气层

![从太空回望被大气包围的蓝色地球](https://raw.githubusercontent.com/WuTongFunnel/Grafun/837d02d0ad87b2defe15a567ecc0ddbbf702e825/showcase/view-69.jpg)

想在创造模式里看见整颗地球，可以先到 **天空与太阳 → 地球半径缩放**，把缩放值调到 `1000`。这时地球半径约为 6,371 格，大气层厚度约为 100 格。从海平面向上飞，先观察地平线的弧度，再继续拉远，直到地球的轮廓进入画面。

## 安装

1. 为 Minecraft Java 版安装与游戏版本匹配的 [Iris](https://www.irisshaders.dev/)。
2. 在 [最新发布页](https://github.com/WuTongFunnel/Grafun/releases/latest) 下载文件名以 `Grafun_Alpha_` 开头的光影包 ZIP。GitHub 自动生成的 `Source code` 是源码归档。
3. 在游戏的视频设置中打开光影包菜单，点击「打开光影包文件夹」，将 ZIP 直接放入该目录。
4. 返回菜单，选择 Grafun 并应用。

开发截图来自 Minecraft Java 版 1.20.4 的 Fabric 环境，拍摄时使用了不同的开发构建和光影设置。当前光影包需要计算着色器和自定义图像支持。

## 实验性功能

| 功能 | 设置位置 | 可以尝试的效果 |
| --- | --- | --- |
| 体素光线追踪 | 光照与阴影 → 体素光线追踪 | 观察洞口的间接光照、树冠下的天空光遮挡和屏幕外物体的反射。 |
| 体积云 | 天空与太阳 → 云层设置 | 在低角度阳光下观察云层自阴影，调整云量、高度、厚度和风速。 |

这两项功能可能增加显卡负载，也可能出现渲染或兼容性问题。建议一次开启一项。若帧率下降，可以先减少追踪光线数量、缩短追踪距离或降低云层步进精度。

遇到问题时，欢迎在 [Issues](https://github.com/WuTongFunnel/Grafun/issues) 附上游戏版本、Iris 版本、显卡型号、光影设置和截图。
