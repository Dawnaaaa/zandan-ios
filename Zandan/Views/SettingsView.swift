import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var store: TaskStore
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true

    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("通知"),
                        footer: Text("只使用系统本地通知，不经过任何服务器。攒单任务会在当前阶段的时间窗开始时提醒，打卡后自动为下一阶段重新排程。")) {
                    Toggle("启用本地通知", isOn: $notificationsEnabled)

                    HStack {
                        Text("系统通知权限")
                        Spacer()
                        Text(statusText)
                            .foregroundColor(statusColor)
                    }

                    if authorizationStatus == .denied {
                        Button("前往系统设置开启") {
                            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                            UIApplication.shared.open(url)
                        }
                    }

                    Button("重新排程提醒") {
                        reschedule()
                        refreshAuthorization()
                    }
                }

                Section(header: Text("数据")) {
                    HStack {
                        Text("任务数量")
                        Spacer()
                        Text("\(store.tasks.count)")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("存储方式")
                        Spacer()
                        Text("本机 JSON 文件")
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("关于")) {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(Self.appVersion)
                            .foregroundColor(.secondary)
                    }
                    Text("所有数据保存在设备本地，卸载应用会一并删除。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .onAppear {
                refreshAuthorization()
            }
            .onChange(of: notificationsEnabled) { enabled in
                if enabled {
                    NotificationScheduler.requestAuthorization { _ in
                        refreshAuthorization()
                    }
                }
                reschedule()
                refreshAuthorization()
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - 辅助

    private var statusText: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return "已允许"
        case .denied:
            return "已拒绝"
        case .notDetermined:
            return "未决定"
        @unknown default:
            return "未知"
        }
    }

    private var statusColor: Color {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .green
        case .denied:
            return .red
        default:
            return .secondary
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func refreshAuthorization() {
        NotificationScheduler.authorizationStatus { status in
            authorizationStatus = status
        }
    }

    private func reschedule() {
        NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
    }
}
