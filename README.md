# Mac Sentinel

`Mac Sentinel` 是一个 macOS 菜单栏安防应用：系统锁屏后自动布防，检测到移动时开始录像，连续 60 秒无移动自动停录，解锁立即停录，系统休眠时完全停止运行。

## 功能

- 菜单栏常驻，主要配置都在菜单中完成
- 系统锁屏自动布防，解锁自动撤防
- 基于帧差的本地移动检测
- 事件录像支持摄像头和麦克风
- 录像目录可自定义，使用安全书签持久化
- 支持开机启动
- 可从 `应用程序`、Spotlight、Launchpad 启动，运行后不常驻 Dock

## 当前行为

- 检测到移动后立即开始录像
- 连续 60 秒无移动后停止录像
- 用户解锁后立即停止录像
- 系统休眠前会主动停止监控和录制
- 系统唤醒后不会恢复之前的录制状态

## 项目结构

- `mac_sentinel/App`: 应用编排、生命周期、状态协调
- `mac_sentinel/Domain`: 领域状态、事件与策略
- `mac_sentinel/Services`: 摄像头采集、录制、权限、电源事件、开机启动等服务
- `mac_sentinel/UI`: 菜单栏 UI 与预览窗口
- `mac_sentinel/Support`: 通用基础类型
- `mac_sentinelTests`: 录制策略、状态机与关键编排测试

## 权限与系统要求

- Xcode 17+
- macOS 26.2 SDK
- 摄像头权限：录像与移动检测
- 麦克风权限：录像时同步录音
- 用户选择目录读写权限：自定义保存位置

## 运行

1. 用 Xcode 打开 [`mac_sentinel.xcodeproj`](/Users/shenzhen/AppleProjects/mac_sentinel/mac_sentinel.xcodeproj)
2. 选择 `mac_sentinel` scheme 并运行
3. 首次启动授予摄像头和麦克风权限
4. 从菜单栏图标打开配置菜单

## 测试

```bash
xcodebuild -project mac_sentinel.xcodeproj -scheme mac_sentinel -destination 'platform=macOS' -only-testing:mac_sentinelTests test
```

如果本机尚未同意 Xcode license，需要先执行：

```bash
sudo xcodebuild -license
```
