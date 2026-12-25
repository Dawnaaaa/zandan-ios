import Combine
import Combine
import Foundation

/// 全部数据保存在应用沙盒内的 JSON 文件里，退出/重启不丢。
final class TaskStore: ObservableObject {
    static let shared = TaskStore()

    @Published private(set) var tasks: [TaskItem] = []

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        let resolved = fileURL ?? TaskStore.defaultFileURL()
        self.fileURL = resolved
        load()
    }

    // MARK: - 读写

    private static func defaultFileURL() -> URL {
        let manager = FileManager.default
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        let directory = base.appendingPathComponent("Zandan", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("tasks.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            tasks = []
            return
        }
        if let decoded = try? JSONDecoder().decode([TaskItem].self, from: data) {
            tasks = decoded
        } else {
            tasks = []
        }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(tasks)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("[Store] 保存失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 增删改

    func upsert(_ task: TaskItem) {
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
        persist()
    }

    func delete(_ taskID: UUID) {
        tasks.removeAll { $0.id == taskID }
        persist()
    }

    func markReminded(_ taskID: UUID, on date: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].lastRemindedDate = TimeUtil.day(date)
        persist()
    }

    // MARK: - 打卡

    /// 推进阶段；末阶段打卡后完成一轮并重置。逻辑与网页版 applyCheckin 一致。
    @discardableResult
    func checkIn(_ taskID: UUID) -> CheckInOutcome? {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return nil }
        var task = tasks[index]
        guard task.kind == .zandan,
              task.stages.indices.contains(task.currentStage) else { return nil }

        let current = task.currentStage
        let stage = task.stages[current]
        guard stage.status == .waiting else { return nil }

        let isLast = current == task.stages.count - 1
        if isLast {
            task.completedCycles += 1
            task.currentStage = 0
            for stageIndex in task.stages.indices {
                task.stages[stageIndex].status = stageIndex == 0 ? .waiting : .pending
            }
        } else {
            task.stages[current].status = .done
            task.stages[current + 1].status = .waiting
            task.currentStage = current + 1
        }

        // 标记今天已提醒：避免刚打卡的新阶段立刻再补发一条，但仍会按计划排今天之后的时间点
        task.lastRemindedDate = TimeUtil.day()
        tasks[index] = task
        persist()

        let next = task.stages.first(where: { $0.status == .waiting })?.name ?? ""
        return CheckInOutcome(completedStage: stage.name,
                              nextStage: next,
                              cycleDone: isLast,
                              cycles: task.completedCycles)
    }
}
