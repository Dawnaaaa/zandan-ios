import Foundation
import UserNotifications

/// 攒单重复提醒的可调参数（存 UserDefaults，设置页用同名 @AppStorage 键读写）
struct ReminderSettings {
    var repeatEnabled: Bool
    /// 常规间隔（分钟）
    var regularInterval: Int
    /// 临界时长（分钟）：窗口结束前多久切换成密集提醒
    var criticalDuration: Int
    /// 临界间隔（分钟）
    var criticalInterval: Int

    static let defaultRepeatEnabled = true
    static let defaultRegularInterval = 60
    static let defaultCriticalDuration = 60
    static let defaultCriticalInterval = 15

    enum Keys {
        static let repeatEnabled = "repeatRemindersEnabled"
        static let regularInterval = "regularIntervalMinutes"
        static let criticalDuration = "criticalDurationMinutes"
        static let criticalInterval = "criticalIntervalMinutes"
    }

    static func load() -> ReminderSettings {
        let defaults = UserDefaults.standard
        let repeatEnabled = defaults.object(forKey: Keys.repeatEnabled) as? Bool ?? defaultRepeatEnabled
        let regular = defaults.object(forKey: Keys.regularInterval) as? Int ?? defaultRegularInterval
        let criticalDuration = defaults.object(forKey: Keys.criticalDuration) as? Int ?? defaultCriticalDuration
        let criticalInterval = defaults.object(forKey: Keys.criticalInterval) as? Int ?? defaultCriticalInterval

        return ReminderSettings(repeatEnabled: repeatEnabled,
                                regularInterval: max(5, regular),
                                criticalDuration: max(0, criticalDuration),
                                criticalInterval: max(5, criticalInterval))
    }
}

/// 本地通知排程。全部按需重建：先清掉本 App 排过的待发通知，再按当前数据 + 提醒节奏重新排。
/// 系统对单个 App 的待发通知上限是 64 条，这里保守限制在 60 条，超量时优先保留最近的提醒。
enum NotificationScheduler {
    static let checkinCategoryID = "ZANDAN_CHECKIN"
    static let checkinActionID = "ZANDAN_CHECKIN_ACTION"
    static let identifierPrefix = "zandan."
    static let maxPendingCount = 60
    /// 每个攒单任务最多先产出多少条候选（之后全局按时间排序截断）
    private static let perTaskCandidateLimit = 60
    /// 向前规划的天数
    private static let horizonDays = 7

    // MARK: - 注册

    static func configure() {
        let action = UNNotificationAction(identifier: checkinActionID,
                                          title: "一键打卡",
                                          options: [.foreground])
        let category = UNNotificationCategory(identifier: checkinCategoryID,
                                              actions: [action],
                                              intentIdentifiers: [],
                                              options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
                completion?(granted)
            }
        }
    }

    static func authorizationStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            DispatchQueue.main.async {
                completion(status)
            }
        }
    }

    /// 当前真正排上的通知条数（用于设置页显示额度）
    static func pendingCount(completion: @escaping (Int) -> Void) {
        UNUserNotificationCenter.current().getPendingNotificationRequests { pending in
            let count = pending.filter { $0.identifier.hasPrefix(identifierPrefix) }.count
            DispatchQueue.main.async {
                completion(count)
            }
        }
    }

    // MARK: - 重建

    static func rebuild(tasks: [TaskItem], enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        let settings = ReminderSettings.load()

        center.getPendingNotificationRequests { pending in
            let identifiers = pending
                .map { $0.identifier }
                .filter { $0.hasPrefix(identifierPrefix) }
            if !identifiers.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: identifiers)
            }

            guard enabled else { return }

            for request in buildRequests(tasks: tasks, settings: settings) {
                center.add(request) { error in
                    if let error = error {
                        print("[Notify] 排程失败 \(request.identifier): \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    static func buildRequests(tasks: [TaskItem], settings: ReminderSettings) -> [UNNotificationRequest] {
        let activeTasks = tasks.filter { $0.active }
        var requests: [UNNotificationRequest] = []
        var budget = maxPendingCount

        // 普通提醒只占 1 条，优先排
        for task in activeTasks where task.kind == .reminder {
            guard budget > 0 else { break }
            if let request = reminderRequest(task) {
                requests.append(request)
                budget -= 1
            }
        }

        // 攒单候选按时间排序，超预算时保留最近的
        var candidates: [(date: Date, request: UNNotificationRequest)] = []
        for task in activeTasks where task.kind == .zandan {
            candidates.append(contentsOf: zandanCandidates(task,
                                                           settings: settings,
                                                           limit: perTaskCandidateLimit))
        }
        candidates.sort { $0.date < $1.date }

        for candidate in candidates.prefix(max(0, budget)) {
            requests.append(candidate.request)
        }

        return requests
    }

    // MARK: - 普通提醒

    private static func reminderRequest(_ task: TaskItem) -> UNNotificationRequest? {
        guard let minutes = TimeUtil.minutes(from: task.time) else { return nil }

        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60

        switch task.repeatRule {
        case .daily:
            break
        case .weekly:
            components.weekday = calendarWeekday(task.weekDay ?? 1)
        case .monthly:
            components.day = task.monthDay ?? 1
        }

        let content = UNMutableNotificationContent()
        content.title = "\(task.emoji) \(task.name)"
        content.body = task.note.isEmpty ? "时间到了，别忘了处理。" : task.note
        content.sound = .default
        content.userInfo = ["taskId": task.id.uuidString]

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        return UNNotificationRequest(identifier: "\(identifierPrefix)reminder.\(task.id.uuidString)",
                                     content: content,
                                     trigger: trigger)
    }

    /// 网页版 weekDay：1 = 周一 ... 7 = 周日；Calendar.weekday：1 = 周日 ... 7 = 周六
    private static func calendarWeekday(_ index: Int) -> Int {
        let clamped = min(max(index, 1), 7)
        return clamped % 7 + 1
    }

    // MARK: - 攒单阶段（时间窗内重复提醒）

    /// 在当前阶段的时间窗内按节奏生成未来提醒：
    /// 常规段每 regularInterval 一条，最后 criticalDuration 分钟内每 criticalInterval 一条。
    private static func zandanCandidates(_ task: TaskItem,
                                         settings: ReminderSettings,
                                         limit: Int) -> [(date: Date, request: UNNotificationRequest)] {
        guard limit > 0,
              task.stages.indices.contains(task.currentStage) else { return [] }

        let stage = task.stages[task.currentStage]
        guard stage.status == .waiting,
              let startMinutes = TimeUtil.minutes(from: stage.startTime),
              let endMinutes = TimeUtil.minutes(from: stage.endTime) else { return [] }

        let calendar = Calendar.current
        let now = Date()
        // start > end 时按跨夜窗口处理；start == end 视为只有那一刻
        let durationMinutes = (endMinutes - startMinutes + 24 * 60) % (24 * 60)
        let criticalMinutes = min(max(0, settings.criticalDuration), durationMinutes)
        let regularStep = TimeInterval(max(5, settings.regularInterval) * 60)
        let criticalStep = TimeInterval(max(5, settings.criticalInterval) * 60)

        var results: [(date: Date, request: UNNotificationRequest)] = []

        for dayOffset in 0..<horizonDays {
            if results.count >= limit { break }
            guard let windowStart = calendar.date(byAdding: .day,
                                                  value: dayOffset,
                                                  to: TimeUtil.date(from: stage.startTime)) else { continue }
            let windowEnd = windowStart.addingTimeInterval(TimeInterval(durationMinutes * 60))

            // 窗口（含结束时刻）都已经过去就跳过这一天
            guard windowEnd.addingTimeInterval(60) > now else { continue }

            var fireDates: [Date] = []
            if !settings.repeatEnabled || durationMinutes == 0 {
                // 关掉重复提醒，或起止时间相同：每天窗口开始只提醒一次
                fireDates = [windowStart]
            } else {
                let criticalStart = windowEnd.addingTimeInterval(-TimeInterval(criticalMinutes * 60))

                var cursor = windowStart
                while cursor < criticalStart {
                    fireDates.append(cursor)
                    cursor = cursor.addingTimeInterval(regularStep)
                }

                if criticalMinutes > 0 {
                    var dense = max(windowStart, criticalStart)
                    while dense <= windowEnd {
                        fireDates.append(dense)
                        dense = dense.addingTimeInterval(criticalStep)
                    }
                }
            }

            for date in fireDates where date > now.addingTimeInterval(30) {
                if results.count >= limit { break }
                results.append((date, zandanRequest(task: task, stage: stage, fireDate: date)))
            }
        }

        return results
    }

    private static func zandanRequest(task: TaskItem,
                                      stage: ZandanStage,
                                      fireDate: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "\(task.emoji) \(task.name) · \(stage.name)"
        content.body = task.note.isEmpty
            ? "现在可以完成「\(stage.name)」的打卡了"
            : task.note
        content.sound = .default
        content.categoryIdentifier = checkinCategoryID
        content.userInfo = [
            "taskId": task.id.uuidString,
            "stageIndex": task.currentStage
        ]

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute],
                                                         from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let identifier = "\(identifierPrefix)\(task.id.uuidString).\(task.currentStage).\(TimeUtil.stampFormatter.string(from: fireDate))"
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
