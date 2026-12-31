# 滚 Gun 插件版 SPEC

Dopamine rootless 插件，与 TrollStore IPA 版（Memory-Cleaner）双轨并行。

## v0.1.0 范围
- 注入 SpringBoard（Filter 仅 com.apple.springboard）。
- 控制中心模块（风图标）点按触发 Darwin 通知 com.jiong.gun.clean。
- 清理：全部已安装应用（用户/侧载/巨魔/苹果自带），排除
  com.opa334.*（巨魔/Dopamine/CCSupport）、SpringBoard、滚自身。
- 先 SIGTERM，复查残留 SIGKILL；随后移除被清理应用的任务窗口卡片
  （SBMainSwitcherViewController 私有接口，respondsToSelector 守卫，
  不可用时只杀进程不崩）。
- SpringBoard 内 Toast 反馈应用数/进程数/约释放内存。
- 日志 /var/mobile/Library/Gun/debug.log。

## 安全
- 不碰注册/图标缓存；不杀系统守护进程（只按应用 bundle 路径匹配）。
- 私有接口全部动态解析 + 守卫；失败降级不崩 SpringBoard。
