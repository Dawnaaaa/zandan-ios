import SwiftUI

struct TaskDetailView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var router = DeepLinkRouter.shared
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @Environment(\.presentationMode) private var presentationMode

    let taskID: UUID

    @State private var showEditor = false
    @State private var activeAlert: ActiveAlert?

    private let background = Color(red: 0.965, green: 0.965, blue: 0.972)

    private enum ActiveAlert: Identifiable {
        case delete
        case result(String)

        var id: String {
            switch self {
            case .delete: return "delete"
            case .result(let message): return "result-\(message)"
            }
        }
    }

    private var task: TaskItem? {
        store.tasks.first { $0.id == taskID }
    }

    var body: some View {
        NavigationView {
            Group {
                if let task = task {
                    ScrollView {
                        VStack(spacing: 14) {
                            header(task)
                            if task.kind == .zandan {
                                if !task.link.isEmpty {
                                    linkCard(task.link)
                                }
                                zandanSection(task)
                            } else {
                                reminderSection(task)
                            }
                        }
                        .padding(16)
                    }
                    .background(background.ignoresSafeArea())
                } else {
                    Text("任务已被删除")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(task?.name ?? "任务详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("编辑任务") { showEditor = true }
                        Button("删除任务", role: .destructive) { activeAlert = .delete }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 18))
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                if let task = task {
                    TaskEditorView(task: task)
                        .environmentObject(store)
                }
            }
            .alert(item: $activeAlert) { alert in
                switch alert {
                case .delete:
                    return Alert(title: Text("确定删除该任务？"),
                                 message: Text("删除后不可恢复。"),
                                 primaryButton: .destructive(Text("删除")) { deleteTask() },
                                 secondaryButton: .cancel(Text("取消")))
                case .result(let message):
                    return Alert(title: Text("打卡成功"),
                                 message: Text(message),
                                 dismissButton: .default(Text("好")))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - 头部

    private func header(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(task.kind.title)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((task.kind == .zandan ? Color.orange : Color.blue).opacity(0.14))
                    .foregroundColor(task.kind == .zandan ? Color.orange : Color.blue)
                    .clipShape(Capsule())

                if task.kind == .zandan {
                    Text(task.cycleText)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.gray.opacity(0.12))
                        .foregroundColor(.secondary)
                        .clipShape(Capsule())
                }

                Spacer()
            }

            Text("\(task.emoji) \(task.name)")
                .font(.title2.weight(.bold))

            if !task.note.isEmpty {
                Text(task.note)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            if task.kind == .zandan {
                Divider()
                HStack {
                    Text("本轮进度")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(task.progressText)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.orange)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.orange.opacity(0.12))
                            .frame(height: 8)
                        Capsule()
                            .fill(LinearGradient(colors: [Color.orange, Color(red: 0.93, green: 0.44, blue: 0.09)],
                                                 startPoint: .leading,
                                                 endPoint: .trailing))
                            .frame(width: max(8, proxy.size.width * progressRatio(task)), height: 8)
                    }
                }
                .frame(height: 8)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
    }

    private func progressRatio(_ task: TaskItem) -> CGFloat {
        guard !task.stages.isEmpty else { return 0 }
        return CGFloat(task.currentStage) / CGFloat(task.stages.count)
    }

    // MARK: - 攒单

    private func linkCard(_ link: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.caption)
                    .foregroundColor(.orange)
                Text("商品链接")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
                Spacer()
            }

            Text(TaobaoOpener.displayText(link))
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)

            HStack(spacing: 10) {
                Button(action: { TaobaoOpener.open(link) }) {
                    Label("打开淘宝", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: { TaobaoOpener.copy(link) }) {
                    Label("复制链接", systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.orange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.orange.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(0.25), lineWidth: 1)
        )
    }

    private func zandanSection(_ task: TaskItem) -> some View {
        VStack(spacing: 10) {
            ForEach(task.stages.indices, id: \.self) { index in
                stageRow(task: task, stage: task.stages[index], index: index)
            }
        }
    }

    private func stageRow(task: TaskItem, stage: ZandanStage, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(color(for: stage.status).opacity(0.14))
                        .frame(width: 28, height: 28)

                    if stage.status == .done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(color(for: .done))
                    } else if stage.status == .waiting {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 12))
                            .foregroundColor(color(for: .waiting))
                    } else {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(stage.name)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(stage.status == .done)
                        .foregroundColor(stage.status == .done ? Color.secondary : Color.primary)

                    HStack(spacing: 8) {
                        Text(stage.dayText)
                        Text(stage.windowText)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }

                Spacer()

                if stage.status == .waiting {
                    Text("待打卡")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.1))
                        .clipShape(Capsule())
                }
            }

            if stage.status == .waiting {
                Button(action: { performCheckIn(task) }) {
                    HStack(spacing: 6) {
                        Image(systemName: task.isLastStage ? "arrow.clockwise" : "checkmark.circle.fill")
                        Text(task.isLastStage ? "完成本轮并重置" : "打卡：已完成")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(task.isLastStage ? Color.green : Color.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(stage.status == .waiting ? Color.blue.opacity(0.25) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }

    private func color(for status: StageStatus) -> Color {
        switch status {
        case .done: return .green
        case .waiting: return .blue
        case .pending: return .gray
        }
    }

    // MARK: - 普通提醒

    private func reminderSection(_ task: TaskItem) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                Text("提醒时间")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(task.time)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundColor(.indigo)
                Text(task.repeatDescription)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.gray.opacity(0.12))
                    .clipShape(Capsule())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))

            VStack(alignment: .leading, spacing: 6) {
                Text("通知预览")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
                Text("🔔 \(task.name)\n\(task.note.isEmpty ? "时间到了，别忘了处理。" : task.note)")
                    .font(.footnote)
                    .foregroundColor(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.blue.opacity(0.08)))

            Text("到点后由系统本地通知提醒，不经过任何服务器。")
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 操作

    private func performCheckIn(_ task: TaskItem) {
        guard let outcome = store.checkIn(task.id) else { return }
        NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)

        if outcome.cycleDone {
            activeAlert = .result("已完成「\(outcome.completedStage)」，新一轮「\(outcome.nextStage)」开始，累计完成 \(outcome.cycles) 轮。")
        } else {
            activeAlert = .result("已完成「\(outcome.completedStage)」，下一阶段「\(outcome.nextStage)」已激活。")
        }
    }

    private func deleteTask() {
        store.delete(taskID)
        notificationsRebuild()
        router.openTaskID = nil
        presentationMode.wrappedValue.dismiss()
    }

    private func notificationsRebuild() {
        NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
    }
}
