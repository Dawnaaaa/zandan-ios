import Foundation
import SwiftUI
import UIKit
import UserNotifications

@main
struct ZandanApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = TaskStore.shared
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onAppear { bootstrap() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
                    }
                }
                .onChange(of: store.tasks) { _ in
                    NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
                }
        }
    }

    private func bootstrap() {
        NotificationScheduler.configure()
        guard notificationsEnabled else { return }
        NotificationScheduler.requestAuthorization(completion: nil)
        NotificationScheduler.rebuild(tasks: store.tasks, enabled: true)
    }
}

/// 通知点击后的跳转：直接打开对应任务详情，或直接完成打卡。
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()

    @Published var openTaskID: UUID?
    @Published var checkInTaskID: UUID?

    private init() {}

    func open(taskID: UUID) {
        openTaskID = taskID
    }

    func requestCheckIn(taskID: UUID) {
        checkInTaskID = taskID
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // App 在前台时也展示横幅，方便直接点打卡
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        defer { completionHandler() }

        let userInfo = response.notification.request.content.userInfo
        guard let idText = userInfo["taskId"] as? String,
              let taskID = UUID(uuidString: idText) else { return }

        let isCheckInAction = response.actionIdentifier == NotificationScheduler.checkinActionID

        DispatchQueue.main.async {
            // 记录今天已提醒，避免前台重建时再次补发
            TaskStore.shared.markReminded(taskID)

            if isCheckInAction {
                DeepLinkRouter.shared.requestCheckIn(taskID: taskID)
            } else {
                DeepLinkRouter.shared.open(taskID: taskID)
            }
        }
    }
}
