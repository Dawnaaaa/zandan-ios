import Foundation

// MARK: - 任务类型

enum TaskKind: String, Codable {
    case zandan
    case reminder

    var title: String {
        switch self {
        case .zandan: return "淘宝攒单"
        case .reminder: return "普通提醒"
        }
    }
}

enum StageStatus: String, Codable {
    case pending
    case waiting
    case done
}

enum RepeatRule: String, Codable, CaseIterable, Identifiable {
    case daily
    case weekly
    case monthly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        }
    }
}

// MARK: - 攒单阶段

struct ZandanStage: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    /// 第几天标记，仅用于展示（与网页版 offsetDay 对齐）
    var offsetDay: Int
    /// "HH:mm"
    var startTime: String
    /// "HH:mm"，跨夜窗口（start > end）同样支持
    var endTime: String
    var status: StageStatus

    init(id: UUID = UUID(),
         name: String,
         offsetDay: Int = 1,
         startTime: String = "00:00",
         endTime: String = "23:59",
         status: StageStatus = .pending) {
        self.id = id
        self.name = name
        self.offsetDay = offsetDay
        self.startTime = startTime
        self.endTime = endTime
        self.status = status
    }

    var windowText: String { "\(startTime) - \(endTime)" }
    var dayText: String { "第 \(offsetDay) 天" }
}

// MARK: - 任务

struct TaskItem: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: TaskKind
    var name: String
    var note: String
    var emoji: String
    var active: Bool
    var link: String
    var startDate: Date

    // 攒单
    var currentStage: Int
    var completedCycles: Int
    var stages: [ZandanStage]
    var lastRemindedDate: String?

    // 普通提醒
    var time: String
    var repeatRule: RepeatRule
    var weekDay: Int?
    var monthDay: Int?
    var lastRun: String?

    init(kind: TaskKind, name: String, note: String = "") {
        self.id = UUID()
        self.kind = kind
        self.name = name
        self.note = note
        self.emoji = kind == .zandan ? "📦" : "⏰"
        self.active = true
        self.link = ""
        self.startDate = Date()
        self.currentStage = 0
        self.completedCycles = 0
        self.stages = kind == .zandan
            ? [ZandanStage(name: "第一阶段", offsetDay: 1, startTime: "00:00", endTime: "23:59", status: .waiting)]
            : []
        self.lastRemindedDate = nil
        self.time = "09:00"
        self.repeatRule = .daily
        self.weekDay = nil
        self.monthDay = nil
        self.lastRun = nil
    }

    static let weekDayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    static func weekDayName(_ index: Int) -> String {
        let clamped = min(max(index, 1), 7)
        return weekDayNames[clamped - 1]
    }

    var activeStage: ZandanStage? {
        guard kind == .zandan, stages.indices.contains(currentStage) else { return nil }
        return stages[currentStage]
    }

    var isLastStage: Bool {
        kind == .zandan && !stages.isEmpty && currentStage == stages.count - 1
    }

    /// 形如 "2 / 3"
    var progressText: String {
        guard kind == .zandan, !stages.isEmpty else { return "-" }
        return "\(min(currentStage + 1, stages.count)) / \(stages.count)"
    }

    var cycleText: String { "第 \(completedCycles + 1) 轮" }

    var repeatDescription: String {
        switch repeatRule {
        case .daily:
            return "每天"
        case .weekly:
            return "每周 \(TaskItem.weekDayName(weekDay ?? 1))"
        case .monthly:
            return "每月 \(monthDay ?? 1) 日"
        }
    }
}

// MARK: - 打卡结果

struct CheckInOutcome {
    let completedStage: String
    let nextStage: String
    let cycleDone: Bool
    let cycles: Int
}

// MARK: - 时间工具

enum TimeUtil {
    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmm"
        return formatter
    }()

    /// "HH:mm" -> 当天分钟数
    static func minutes(from text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return hour * 60 + minute
    }

    /// "HH:mm" -> 今天的对应时间点
    static func date(from text: String) -> Date {
        let total = minutes(from: text) ?? 9 * 60
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = total / 60
        components.minute = total % 60
        components.second = 0
        return calendar.date(from: components) ?? Date()
    }

    /// Date -> "HH:mm"
    static func string(from date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    /// 形如 "2026-12-25"
    static func day(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }
}
