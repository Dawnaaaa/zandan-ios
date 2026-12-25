import Foundation
import UserNotifications

/// 本地通知排程。全部按需重建：先清掉本 App 排过的待发通知，再按当前数据重新排。
/// 系统对单个 App 的待发通知有上限（64 条），这里保守限制在 60 条以内。
enum NotificationScheduler {
    static let checkinCategoryID = "ZANDAN_CHECKIN"
    static let checkinActionID = "ZANDAN_CHECKIN_ACTION"
    static let identifierPrefix = "zandan."
    static let maxPendingCount = 60
    /// 普通攒单阶段提前排的天数，配合每次前台/数据变更重建，形成滚动窗口
    static let plannedDays = 7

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

    // MARK: - 重建

    static func rebuild(tasks: [TaskItem], enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let identifiers = pending
                .map { $0.identifier }
                .filter { $0.hasPrefix(identifierPrefix) }
            if !identifiers.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: identifiers)
            }

            guard enabled else { return }

            for request in buildRequests(tasks: tasks) {
                center.add(request) { error in
                    if let error = error {
                        print("[Notify] 排程失败 \(request.identifier): \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    static func buildRequests(tasks: [TaskItem]) -> [UNNotificationRequest] {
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

        for task in activeTasks where task.kind == .zandan {
            guard budget > 0 else { break }
            let list = zandanRequests(task, limit: min(plannedDays, budget))
            requests.append(contentsOf: list)
            budget -= list.count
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

    // MARK: - 攒单阶段

    private static func zandanRequests(_ task: TaskItem, limit: Int) -> [UNNotificationRequest] {
        guard limit > 0,
              task.stages.indices.contains(task.currentStage) else { return [] }

        let stage = task.stages[task.currentStage]
        guard stage.status == .waiting,
              let startMinutes = TimeUtil.minutes(from: stage.startTime) else { return [] }

        let calendar = Calendar.current
        let now = Date()
        let today = TimeUtil.day(now)
        var fireDates: [Date] = []

        // 今天的窗口还开着且今天还没提醒过：补一条（1 分钟后触发）
        if task.lastRemindedDate != today,
           isInsideWindow(now: now,
                          startMinutes: startMinutes,
                          endMinutes: TimeUtil.minutes(from: stage.endTime)) {
            fireDates.append(now.addingTimeInterval(60))
        }

        var dayOffset = 0
        while fireDates.count < limit && dayOffset <= limit + 7 {
            if let candidate = calendar.date(byAdding: .day,
                                             value: dayOffset,
                                             to: TimeUtil.date(from: stage.startTime)),
               candidate.timeIntervalSince(now) > 60 {
                fireDates.append(candidate)
            }
            dayOffset += 1
        }

        return fireDates.prefix(limit).map { date in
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

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let identifier = "\(identifierPrefix)\(task.id.uuidString).\(task.currentStage).\(TimeUtil.stampFormatter.string(from: date))"
            return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        }
    }

    private static func isInsideWindow(now: Date, startMinutes: Int, endMinutes: Int?) -> Bool {
        let calendar = Calendar.current
        let nowMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        guard let end = endMinutes else { return nowMinutes >= startMinutes }
        if startMinutes <= end {
            return nowMinutes >= startMinutes && nowMinutes <= end
        }
        // 跨夜窗口，例如 22:00 - 02:00
        return nowMinutes >= startMinutes || nowMinutes <= end
    }
}
