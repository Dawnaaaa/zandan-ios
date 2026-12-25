import SwiftUI

struct TaskListView: View {
    @EnvironmentObject private var store: TaskStore
    @ObservedObject private var router = DeepLinkRouter.shared

    @State private var showEditor = false

    private let background = Color(red: 0.965, green: 0.965, blue: 0.972)

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if store.tasks.isEmpty {
                        emptyState
                    } else {
                        ForEach(store.tasks) { task in
                            TaskCardView(task: task)
                                .onTapGesture { router.openTaskID = task.id }
                        }
                    }

                    addButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(background.ignoresSafeArea())
            .navigationTitle("攒单助手")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showEditor = true }) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.orange)
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                TaskEditorView(task: nil)
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(.orange.opacity(0.6))
            Text("还没有任务")
                .font(.headline)
            Text("新建一个攒单任务或普通提醒，全部数据只存在本机。")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    private var addButton: some View {
        Button(action: { showEditor = true }) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                Text("添加新提醒")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .foregroundColor(Color.gray.opacity(0.35))
            )
        }
    }
}

// MARK: - 任务卡片

struct TaskCardView: View {
    let task: TaskItem

    private var isZandan: Bool { task.kind == .zandan }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(isZandan ? "淘宝攒单" : "普通提醒")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((isZandan ? Color.orange : Color.blue).opacity(0.14))
                    .foregroundColor(isZandan ? Color.orange : Color.blue)
                    .clipShape(Capsule())

                if isZandan {
                    Text(task.cycleText)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.gray.opacity(0.12))
                        .foregroundColor(.secondary)
                        .clipShape(Capsule())
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }

            Text("\(task.emoji) \(task.name)")
                .font(.headline)
                .foregroundColor(.primary)
                .lineLimit(1)

            if isZandan {
                zandanBody
                if !task.link.isEmpty {
                    linkButton
                }
            } else {
                reminderBody
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
        .contentShape(Rectangle())
    }

    private var progressRatio: CGFloat {
        guard !task.stages.isEmpty else { return 0 }
        return CGFloat(task.currentStage) / CGFloat(task.stages.count)
    }

    private var zandanBody: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                        .frame(height: 7)
                    Capsule()
                        .fill(LinearGradient(colors: [Color.orange, Color(red: 0.93, green: 0.44, blue: 0.09)],
                                             startPoint: .leading,
                                             endPoint: .trailing))
                        .frame(width: max(7, proxy.size.width * progressRatio), height: 7)
                }
            }
            .frame(height: 7)

            HStack(spacing: 6) {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 6, height: 6)
                Text(task.activeStage?.name ?? "暂无阶段")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Spacer()
                if let stage = task.activeStage {
                    Text(stage.windowText)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var linkButton: some View {
        Button(action: { TaobaoOpener.open(task.link) }) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.right.square")
                    .font(.caption2)
                Text("打开淘宝")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(TaobaoOpener.displayText(task.link))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .foregroundColor(.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var reminderBody: some View {
        HStack(alignment: .center) {
            Text(task.time)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(.indigo)

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(task.repeatDescription)
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.secondary)
                Text(task.note.isEmpty ? "到点提醒" : task.note)
                    .font(.caption2)
                    .foregroundColor(Color.secondary.opacity(0.8))
                    .lineLimit(1)
            }
        }
    }
}
