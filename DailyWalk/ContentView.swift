import SwiftUI

private enum Mode: String, CaseIterable {
    case topUp = "补到目标"
    case add = "增加步数"
}

struct ContentView: View {
    @StateObject private var health = HealthManager()
    @State private var mode: Mode = .topUp
    @State private var target: Double = 10000
    @State private var showDeleteConfirm = false
    @State private var justWrote = false
    @AppStorage("dailyGoal") private var dailyGoal: Double = 10000

    private let accent = Color(red: 0.20, green: 0.84, blue: 0.48)
    private let teal = Color(red: 0.05, green: 0.55, blue: 0.58)

    private var stepsToWrite: Int {
        switch mode {
        case .topUp: return max(0, Int(target) - health.todaySteps)
        case .add: return Int(target)
        }
    }

    private var preview: [HourBucket] { health.plan(total: stepsToWrite) }

    var body: some View {
        ZStack {
            background
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    header
                    ringCard
                    controlCard
                    writeButton
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .task {
            if !health.authorized {
                await health.requestAuthorization()
            }
        }
        .confirmationDialog("删除本 App 今日写入的全部数据？",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task { await health.deleteOwnToday() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Color(red: 0.03, green: 0.05, blue: 0.05).ignoresSafeArea()
            RadialGradient(colors: [teal.opacity(0.45), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()
            RadialGradient(colors: [accent.opacity(0.28), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 560)
                .ignoresSafeArea()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("每日步行")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(Date.now.formatted(.dateTime.month().day().weekday(.wide)))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await health.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(PressStyle())
        }
    }

    // MARK: - Ring card

    private var ringCard: some View {
        let progress = min(1.0, Double(health.todaySteps) / max(1, dailyGoal))
        return VStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.10), lineWidth: 20)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(colors: [teal, accent],
                                        center: .center,
                                        startAngle: .degrees(-90),
                                        endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: 20, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.9, dampingFraction: 0.85), value: progress)
                VStack(spacing: 2) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(health.todaySteps.formatted())
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: health.todaySteps)
                    Text("今日步数 · 目标 \(Int(dailyGoal).formatted())")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: 232, height: 232)
            .padding(.top, 6)

            HStack(spacing: 12) {
                statChip(icon: "plus.circle.fill",
                         label: "本 App 已补",
                         value: "\(health.ownStepsToday.formatted()) 步")
                statChip(icon: "point.topleft.down.curvedto.point.bottomright.up",
                         label: "约合距离",
                         value: String(format: "%.1f 公里", Double(health.todaySteps) * 0.72 / 1000))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func statChip(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(accent)
                .font(.system(size: 17, weight: .semibold))
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
                Text(value)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Controls

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("模式", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Int(target).formatted())
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(mode == .topUp ? "步目标" : "步")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                if stepsToWrite > 0 {
                    Text("将写入 +\(stepsToWrite.formatted())")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(accent.opacity(0.15), in: Capsule())
                } else {
                    Text("已达目标")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.08), in: Capsule())
                }
            }

            Slider(value: $target, in: 1000...30000, step: 500)
                .tint(accent)
                .onChange(of: target) { _ in
                    UISelectionFeedbackGenerator().selectionChanged()
                }

            HStack(spacing: 9) {
                ForEach([5000, 8000, 10000, 15000, 20000], id: \.self) { value in
                    Button {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                            target = Double(value)
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Text("\(value / 1000)千")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Int(target) == value ? .black : .white.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Int(target) == value ? accent : .white.opacity(0.09),
                                        in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }

            if !preview.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("分布预览 · 按一天的活动曲线分段写入")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                    previewBars
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var previewBars: some View {
        let maxSteps = max(1, preview.map(\.steps).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(preview) { bucket in
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [accent, teal],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: max(5, 56 * CGFloat(bucket.steps) / CGFloat(maxSteps)))
                    Text("\(bucket.hour)")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 78, alignment: .bottom)
        .animation(.spring(response: 0.55, dampingFraction: 0.88), value: stepsToWrite)
    }

    // MARK: - Actions

    private var writeButton: some View {
        VStack(spacing: 14) {
            Button {
                Task {
                    let ok = await health.write(total: stepsToWrite)
                    if ok {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                            justWrote = true
                        }
                        try? await Task.sleep(nanoseconds: 1_600_000_000)
                        withAnimation { justWrote = false }
                    } else {
                        UINotificationFeedbackGenerator().notificationOccurred(.error)
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    if health.isWorking {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: justWrote ? "checkmark.circle.fill" : "figure.walk.motion")
                            .font(.system(size: 19, weight: .bold))
                    }
                    Text(justWrote ? "写入成功" : "写入健康")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 17)
                .background(
                    LinearGradient(colors: [accent, Color(red: 0.16, green: 0.72, blue: 0.55)],
                                   startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .shadow(color: accent.opacity(0.35), radius: 18, y: 8)
                .opacity(stepsToWrite > 0 && !health.isWorking ? 1 : 0.45)
            }
            .buttonStyle(PressStyle())
            .disabled(stepsToWrite == 0 || health.isWorking)

            if health.ownStepsToday > 0 {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("撤销本 App 今日写入", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(PressStyle())
            }

            if let message = health.statusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if health.todaySteps == 0 {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("步数显示为 0？点此检查健康授权", systemImage: "heart.text.square")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(accent.opacity(0.14), in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
            Text("步数会连同距离、活动能量一起写入「健康」。\n微信运动等第三方排行不保证全额计入，建议先小量测试。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.38))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
        }
        .padding(.top, 2)
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
