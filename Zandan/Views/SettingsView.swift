import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var store: TaskStore
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("repeatRemindersEnabled") private var repeatRemindersEnabled = true
    @AppStorage("regularIntervalMinutes") private var regularIntervalMinutes = 60
    @AppStorage("criticalDurationMinutes") private var criticalDurationMinutes = 60
    @AppStorage("criticalIntervalMinutes") private var criticalIntervalMinutes = 15

    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var pendingCount = 0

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

                Section(header: Text("攒单提醒节奏"),
                        footer: Text("阶段时间窗内每 \(regularIntervalMinutes) 分钟提醒一次；窗口结束前最后 \(criticalDurationMinutes) 分钟改成每 \(criticalIntervalMinutes) 分钟一次。打卡后立即停止本阶段提醒，窗口结束后当天不再提醒，新阶段重新排。")) {
                    Toggle("阶段内重复提醒", isOn: $repeatRemindersEnabled)

                    if repeatRemindersEnabled {
                        Picker("常规间隔", selection: $regularIntervalMinutes) {
                            ForEach([15, 20, 30, 45, 60, 90, 120, 180, 240], id: \.self) { minutes in
                                Text("\(minutes) 分钟").tag(minutes)
                            }
                        }

                        Picker("临界时长", selection: $criticalDurationMinutes) {
                            ForEach([0, 15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                                Text(minutes == 0 ? "不启用临界" : "\(minutes) 分钟").tag(minutes)
                            }
                        }

                        Picker("临界间隔", selection: $criticalIntervalMinutes) {
                            ForEach([5, 10, 15, 20, 30], id: \.self) { minutes in
                                Text("\(minutes) 分钟").tag(minutes)
                            }
                        }
                    }

                    HStack {
                        Text("已排程提醒")
                        Spacer()
                        Text("\(pendingCount) / \(NotificationScheduler.maxPendingCount)")
                            .foregroundColor(.secondary)
                    }

                    if pendingCount >= NotificationScheduler.maxPendingCount - 12 {
                        Text("已接近上限（系统上限 64 条，这里保守按 60 条）。建议调大常规间隔或临界间隔，否则较晚的提醒会被挤掉。")
                            .font(.caption)
                            .foregroundColor(.orange)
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
                refreshPendingCount(after: 0.2)
            }
            .onChange(of: notificationsEnabled) { enabled in
                if enabled {
                    NotificationScheduler.requestAuthorization { _ in
                        refreshAuthorization()
                    }
                }
                applyScheduleChanges()
            }
            .onChange(of: repeatRemindersEnabled) { _ in applyScheduleChanges() }
            .onChange(of: regularIntervalMinutes) { _ in applyScheduleChanges() }
            .onChange(of: criticalDurationMinutes) { _ in applyScheduleChanges() }
            .onChange(of: criticalIntervalMinutes) { _ in applyScheduleChanges() }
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

    /// 设置项变化：重建排程 + 刷新已排条数
    private func applyScheduleChanges() {
        reschedule()
        refreshAuthorization()
        refreshPendingCount(after: 0.8)
    }

    private func refreshPendingCount(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            NotificationScheduler.pendingCount { count in
                pendingCount = count
            }
        }
    }
}
