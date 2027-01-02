# Dopamine-Gun（滚 · 插件版）

<p align="center"><strong>简体中文</strong> | <a href="README.en.md">English</a></p>

「滚」的 Dopamine 越狱插件版：控制中心点一下，清理全部后台应用，
连任务窗口卡片和通知中心全部通知一起移除。与 TrollStore IPA 版
[Memory-Cleaner](https://github.com/Jiong-Vip/Memory-Cleaner) 双轨并行，
IPA 版重启后也能用，插件版清理更彻底。

## 功能

- 控制中心模块（垃圾桶图标）一键触发，任何界面都能清。
- 清理范围：用户、侧载、巨魔与苹果自带应用；不碰巨魔本体
  （`com.opa334.*`）、SpringBoard 和系统守护进程。
- 先 SIGTERM，复查残留再 SIGKILL；随后移除被清理应用的
  任务窗口卡片。
- 同时清空通知中心与锁屏的全部通知卡片（实时活动不动）。
- SpringBoard 内单行 Toast 反馈应用数、进程数、约释放内存与通知数。

注意：iOS 本来就会把挂起应用留在内存作缓存、压力大时自动回收。
杀后台能立刻释放内存，但这些应用下次启动会变慢。

## 安装

需要 iOS 16 + Dopamine rootless 越狱 + CCSupport。从最新
[Release](https://github.com/Jiong-Vip/Dopamine-Gun/releases) 下载
`.deb`，用 Sileo/Zebra 安装，注销（Respring）后在控制中心设置里
添加「滚」模块。

## 构建

GitHub Actions（macos-15）自动构建 rootless deb，见
`.github/workflows/build.yml`。

## 联系方式

通过 Telegram 双向机器人 [@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot)
联系作者，消息会转发给 Jiong 本人。请勿发送密码或令牌，回复
尽力而为。

## 免责声明

- 本项目**与 Apple Inc. 无任何关联，未获其认可或赞助**。
  Apple、iOS、iPhone 为 Apple Inc. 的商标。
- 使用私有接口，仅供个人学习与研究；杀进程等操作后果自负，
  作者不对设备、数据或越狱环境损坏负责。

## 许可

MITNC-1.1（MIT + No Capture），源码可用，非 OSI 开源许可，
GitHub 显示为 Other。详见 [LICENSE](LICENSE)。
