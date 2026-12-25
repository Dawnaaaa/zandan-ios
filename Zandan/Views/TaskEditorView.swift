import SwiftUI

struct TaskEditorView: View {
    @EnvironmentObject private var store: TaskStore
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @Environment(\.presentationMode) private var presentationMode

    private let original: TaskItem?

    @State private var kind: TaskKind
    @State private var name: String
    @State private var note: String
    @State private var stages: [ZandanStage]
    @State private var time: Date
    @State private var repeatRule: RepeatRule
    @State private var weekDay: Int
    @State private var monthDay: Int
    @State private var link: String
    @State private var pasteText = ""
    @State private var linkError: String?
    @State private var isResolvingLink = false
    @State private var alertText: String?

    init(task: TaskItem?) {
        original = task

        let defaultStage = ZandanStage(name: "第一阶段",
                                       offsetDay: 1,
                                       startTime: "00:00",
                                       endTime: "23:59",
                                       status: .waiting)

        var initialStages: [ZandanStage] = [defaultStage]
        if let task = task, !task.stages.isEmpty {
            initialStages = task.stages
        }

        _kind = State(initialValue: task?.kind ?? .zandan)
        _name = State(initialValue: task?.name ?? "")
        _note = State(initialValue: task?.note ?? "")
        _stages = State(initialValue: initialStages)
        _time = State(initialValue: TimeUtil.date(from: task?.time ?? "09:00"))
        _repeatRule = State(initialValue: task?.repeatRule ?? .daily)
        _weekDay = State(initialValue: task?.weekDay ?? 1)
        _monthDay = State(initialValue: task?.monthDay ?? 1)
        _link = State(initialValue: task?.link ?? "")
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    if original == nil {
                        Picker("任务类型", selection: $kind) {
                            Text("攒单任务").tag(TaskKind.zandan)
                            Text("普通提醒").tag(TaskKind.reminder)
                        }
                        .pickerStyle(SegmentedPickerStyle())
                    }

                    TextField("任务名称", text: $name)
                    TextField("备注 / 通知内容（可选）", text: $note)
                }

                if kind == .zandan {
                    stageSection
                    linkSection
                } else {
                    reminderSection
                }
            }
            .navigationTitle(original == nil ? "新建任务" : "编辑任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { save() }
                        .font(.body.weight(.semibold))
                }
            }
            .alert(isPresented: Binding(
                get: { alertText != nil },
                set: { if !$0 { alertText = nil } }
            )) {
                Alert(title: Text("提示"),
                      message: Text(alertText ?? ""),
                      dismissButton: .default(Text("好")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - 攒单阶段

    private var stageSection: some View {
        Section(header: Text("阶段规划"),
                footer: Text("当前阶段到达「开始时间」时会收到本地通知，打卡后自动推进到下一阶段；最后阶段打卡后完成一轮并重置。")) {
            ForEach($stages) { $stage in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("阶段名称", text: $stage.name)
                        if stages.count > 1 {
                            Button(action: { removeStage(id: stage.id) }) {
                                Image(systemName: "trash")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                    }

                    Stepper("第 \(stage.offsetDay) 天", value: $stage.offsetDay, in: 0...60)

                    HStack {
                        Text("开始时间")
                            .foregroundColor(.secondary)
                        Spacer()
                        DatePicker("",
                                   selection: timeBinding($stage, keyPath: \.startTime),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }

                    HStack {
                        Text("结束时间")
                            .foregroundColor(.secondary)
                        Spacer()
                        DatePicker("",
                                   selection: timeBinding($stage, keyPath: \.endTime),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                }
                .padding(.vertical, 4)
            }

            Button(action: addStage) {
                Label("添加阶段", systemImage: "plus.circle.fill")
            }
        }
    }

    private func timeBinding(_ stage: Binding<ZandanStage>,
                             keyPath: WritableKeyPath<ZandanStage, String>) -> Binding<Date> {
        Binding(
            get: { TimeUtil.date(from: stage.wrappedValue[keyPath: keyPath]) },
            set: { newValue in
                stage.wrappedValue[keyPath: keyPath] = TimeUtil.string(from: newValue)
            }
        )
    }

    private func addStage() {
        let next = ZandanStage(name: "第\(stages.count + 1)阶段",
                               offsetDay: (stages.last?.offsetDay ?? 0) + 1,
                               startTime: "00:00",
                               endTime: "23:59",
                               status: .pending)
        stages.append(next)
    }

    private func removeStage(id: UUID) {
        guard stages.count > 1 else { return }
        stages.removeAll { $0.id == id }
    }

    // MARK: - 商品链接

    private var linkSection: some View {
        Section(header: Text("商品链接"),
                footer: Text("粘贴淘宝分享文本（短链、口令、完整链接混排都可以）会自动提取并跟随短链解析出真实商品地址；只有淘口令时无法解析，需要先在淘宝里「分享 → 复制链接」。")) {
            if !link.isEmpty {
                HStack(spacing: 8) {
                    Text(link)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button(action: { TaobaoOpener.copy(link) }) {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(BorderlessButtonStyle())
                }
            }

            TextEditor(text: $pasteText)
                .font(.footnote)
                .frame(minHeight: 76)

            HStack {
                Button(action: resolvePastedLink) {
                    if isResolvingLink {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("正在解析…")
                        }
                    } else {
                        Text("识别并填入链接")
                    }
                }
                .disabled(isResolvingLink || pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                if !link.isEmpty {
                    Button("清空链接") {
                        link = ""
                        linkError = nil
                    }
                    .foregroundColor(.red)
                }
            }

            if let linkError = linkError {
                Text(linkError)
                    .font(.caption)
                    .foregroundColor(.red)
            } else if !link.isEmpty {
                Text("已填入商品链接")
                    .font(.caption)
                    .foregroundColor(.green)
            }
        }
    }

    private func resolvePastedLink() {
        linkError = nil
        isResolvingLink = true

        TaobaoLinkResolver.resolve(fromPaste: pasteText) { result in
            isResolvingLink = false
            switch result {
            case .success(let url):
                link = url.absoluteString
                pasteText = ""
            case .failure(let error):
                // 内联红字 + 弹窗各显示一次，避免错误原因被表单行截断吞掉
                linkError = error.message
                alertText = error.message
            }
        }
    }

    // MARK: - 普通提醒

    private var reminderSection: some View {
        Section(header: Text("提醒规则")) {
            DatePicker("提醒时间", selection: $time, displayedComponents: .hourAndMinute)

            Picker("重复频率", selection: $repeatRule) {
                ForEach(RepeatRule.allCases) { rule in
                    Text(rule.title).tag(rule)
                }
            }

            if repeatRule == .weekly {
                Picker("星期", selection: $weekDay) {
                    ForEach(1...7, id: \.self) { day in
                        Text(TaskItem.weekDayName(day)).tag(day)
                    }
                }
            }

            if repeatRule == .monthly {
                Picker("日期", selection: $monthDay) {
                    ForEach(1...31, id: \.self) { day in
                        Text("\(day) 日").tag(day)
                    }
                }
            }
        }
    }

    // MARK: - 保存

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            alertText = "请填写任务名称"
            return
        }

        var task = original ?? TaskItem(kind: kind, name: trimmedName)
        task.kind = original?.kind ?? kind
        task.name = trimmedName
        task.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        task.link = link.trimmingCharacters(in: .whitespacesAndNewlines)

        if task.kind == .zandan {
            let cleaned = stages.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            guard !cleaned.isEmpty else {
                alertText = "至少保留一个阶段"
                return
            }

            let current = min(max(original?.currentStage ?? 0, 0), cleaned.count - 1)
            task.currentStage = current
            task.stages = cleaned.enumerated().map { index, stage in
                var copy = stage
                copy.name = stage.name.trimmingCharacters(in: .whitespaces)
                if index < current {
                    copy.status = .done
                } else if index == current {
                    copy.status = .waiting
                } else {
                    copy.status = .pending
                }
                return copy
            }
        } else {
            task.time = TimeUtil.string(from: time)
            task.repeatRule = repeatRule
            task.weekDay = repeatRule == .weekly ? weekDay : nil
            task.monthDay = repeatRule == .monthly ? monthDay : nil
        }

        store.upsert(task)
        NotificationScheduler.rebuild(tasks: store.tasks, enabled: notificationsEnabled)
        presentationMode.wrappedValue.dismiss()
    }
}
