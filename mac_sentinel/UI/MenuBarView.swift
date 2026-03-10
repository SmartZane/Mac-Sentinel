import SwiftUI

struct MenuBarView: View {
    @ObservedObject var coordinator: AppCoordinator

    private let ink = Color(red: 0.09, green: 0.12, blue: 0.16)
    private let accent = Color(red: 0.83, green: 0.31, blue: 0.20)
    private let baseSize: CGFloat = 13

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("最近事件：\(eventDisplayText)")
                .font(.system(size: baseSize, weight: .regular, design: .rounded))
                .foregroundStyle(ink.opacity(0.82))
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 4) {
                Text("授权状态")
                    .font(.system(size: baseSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink.opacity(0.75))
                Text("摄像头：\(cameraPermissionText)")
                    .font(.system(size: baseSize, weight: .regular, design: .rounded))
                    .foregroundStyle(ink.opacity(0.82))
                Text("麦克风：\(microphonePermissionText)")
                    .font(.system(size: baseSize, weight: .regular, design: .rounded))
                    .foregroundStyle(ink.opacity(0.82))
                Text("目录访问：\(coordinator.recordingFolderStatusText)")
                    .font(.system(size: baseSize, weight: .regular, design: .rounded))
                    .foregroundStyle(ink.opacity(0.82))
            }

            Divider()

            commandButton(coordinator.isPreviewOpen ? "关闭预览" : "打开预览", symbol: coordinator.isPreviewOpen ? "video.slash" : "video") {
                coordinator.togglePreviewWindow()
            }
            .disabled(coordinator.permissionState != .authorized)

            commandButton("打开录像目录", symbol: "folder") {
                coordinator.openRecordingsFolder()
            }

            commandButton("更改录像目录", symbol: "slider.horizontal.3") {
                coordinator.chooseRecordingFolder()
            }

            Toggle(isOn: Binding(
                get: { coordinator.launchesAtLoginEnabled },
                set: { coordinator.setLaunchesAtLoginEnabled($0) }
            )) {
                HStack(spacing: 9) {
                    Image(systemName: "power.circle")
                        .frame(width: 14)
                    Text(launchAtLoginTitle)
                }
            }
            .toggleStyle(.checkbox)
            .font(.system(size: baseSize, weight: .regular, design: .rounded))
            .foregroundStyle(ink)

            if coordinator.permissionState == .denied || coordinator.permissionState == .restricted {
                commandButton("摄像头权限设置", symbol: "camera") {
                    coordinator.openCameraPrivacySettings()
                }
            }

            if coordinator.microphonePermissionState == .denied || coordinator.microphonePermissionState == .restricted {
                commandButton("麦克风权限设置", symbol: "mic") {
                    coordinator.openMicrophonePrivacySettings()
                }
            }

            Divider()

            Button("退出哨兵") {
                coordinator.quitApp()
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.regular)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
        .frame(width: 280)
        .background(Color(red: 0.97, green: 0.96, blue: 0.93))
        .onAppear { coordinator.startIfNeeded() }
    }

    private func commandButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .frame(width: 14)
                Text(title)
                Spacer()
            }
            .font(.system(size: baseSize, weight: .regular, design: .rounded))
            .foregroundStyle(ink)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var cameraPermissionText: String {
        switch coordinator.permissionState {
        case .authorized: return "已授权"
        case .notDetermined: return "未请求"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        }
    }

    private var microphonePermissionText: String {
        switch coordinator.microphonePermissionState {
        case .authorized: return "已授权"
        case .notDetermined: return "未请求"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        }
    }

    private var eventDisplayText: String {
        if coordinator.lastEvent == .idle {
            return "待命中（暂无新事件）"
        }
        return coordinator.lastEventText
    }

    private var launchAtLoginTitle: String {
        switch coordinator.launchAtLoginStatus {
        case .enabled:
            return "开机启动"
        case .notRegistered:
            return "开机启动"
        case .requiresApproval:
            return "开机启动（等待系统批准）"
        case .unavailable:
            return "开机启动（当前不可用）"
        }
    }
}
