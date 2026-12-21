# Grafun

**从脚下的水波，到大气层之外的银河。**

[下载 Grafun Alpha 0.4.1](https://github.com/WuTongFunnel/Grafun/releases/download/Grafun_Alpha_0.4.1/Grafun_Alpha_0.4.1.zip)　·　[安装方法](#安装)　·　[最新版本](https://github.com/WuTongFunnel/Grafun/releases/latest)　·　[版本历程](https://github.com/WuTongFunnel/Grafun/releases)

![银河从地球夜侧升起，一线绿色气辉勾勒出地平线](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-7.png)

在 Minecraft 里一直往上飞，直到地平线弯成一道弧。穿过大气层之后，回头看一眼你刚才站过的世界。

Grafun 是 WuTongFunnel 为 Minecraft Java 版开发的 Iris 光影包。它把地面上的日落、高空的气辉和太空中的地球放在同一个大气模型里。下面的游戏截图均可点击查看 **2560 × 1600 原图**。

## 在雪岸等一次日落

![金色晚霞掠过雪岸，夕阳从针叶林间透出](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-0.png)

太阳贴近海面时，阳光要穿过更长的一段大气。远处的云底先染上橙色，背光的雪坡还留着一层冷蓝。打开实验性体积云，可以在 **天空与太阳 → 云层设置** 里调整云层的厚度、高度和风速。

## 走进树荫

![从热带草原的草丛里仰望金合欢树冠](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-17.png)

在草原上找一棵金合欢树，走到树冠下抬头看。叶片之间漏下直射光，朝下的树枝也能收到来自地面的反射光。打开 **光照与阴影 → 体素光线追踪**，可以观察附近方块怎样遮挡天空光，又怎样把光反射到阴影里。

## 从浅滩潜入海底

![浅滩的碧绿色波纹折弯了水下沙块的轮廓](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-81.png)

站在岸边看，水底方块的直线会随着波浪弯曲。水面的起伏、倒影和水底流动的亮纹共用一套波浪数据。把视角压低，水面反射逐渐盖过水底的细节。

![从海底仰望穿过海带林的阳光](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-95.png)

潜下去，再朝阳光游。刚才映着天空的那片水面，现在成了头顶的光源。

**光照与阴影 → 水面设置** 可分别调整折射、焦散和水面高度偏移。关闭高度偏移，水面几何会保持平整，同时保留波纹的光照细节。

## 把镜头对准逆光

![太阳从城市水岸的桥塔间透出，光束穿过建筑投向水面](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-72.png)

让太阳从桥塔后面露出来，观察天空的高光和桥下的暗部。自动曝光会随画面明暗逐渐适应。想保留夕阳的暖色，可以固定机位，切换白平衡模式，看看哪一种更接近你眼里的黄昏。

- **曝光与适应**　可调整曝光补偿、高光压缩和色调映射，选择 Filmic、AgX 或 ACES。
- **后期处理 → 白平衡**　可选余弦加权、白点法、灰度世界或虚拟白卡。虚拟白卡根据相机附近的照明估算白色。

## 飞出大气层

![从太空回望蓝色地球和明亮的大气边缘](https://raw.githubusercontent.com/WuTongFunnel/Grafun/191846dbb62d115560370eb94f1ea448967f4772/fullsize/grafun-69.png)

想自己拍到这样的画面，可以在创造模式里试试这条路线。

1. 在 **天空与太阳** 中把 **地球半径缩放** 设为 `1000`。此时地球半径约为 6,371 格，大气层厚度约为 100 格。
2. 从海平面向上飞，越过大气层后继续升高，低头看向地球，直到整个圆盘进入画面。
3. 在夜间把视线移向地球边缘。打开 **天空与太阳 → 气辉**，寻找首图里的绿色弧线。

**高级 → 星光大气散射** 让星光也参与大气照明。计算时会排除被地球遮住的方向，并考虑星光沿途的衰减。气辉与星光散射可以独立开关。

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
