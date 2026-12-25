import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var router = DeepLinkRouter.shared
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true

    /// 通知点击 / 卡片点击都通过 router.openTaskID 驱动同一个详情弹层
    private var presentedTask: Binding<TaskItem?> {
        Binding(
            get: { router.openTaskID.flatMap { id in store.tasks.first { $0.id == id } } },
            set: { newValue in
                if newValue == nil {
                    router.openTaskID = nil
                }
            }
        )
    }

    var body: some View {
        TabView {
            TaskListView()
                .tabItem {
                    Label("任务", systemImage: "bell")
                }

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
        }
        .sheet(item: presentedTask) { task in
            TaskDetailView(taskID: task.id)
                .environmentObject(store)
        }
        .onChange(of: router.checkInTaskID) { taskID in
            handleQuickCheckIn(taskID)
        }
    }

    /// 通知上的「一键打卡」按钮
    private func handleQuickCheckIn(_ taskID: UUID?) {
        guard let taskID = taskID else { return }
        router.checkInTaskID = nil

        if store.checkIn(taskID) != nil {
            NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
        }
        router.openTaskID = taskID
    }
}
