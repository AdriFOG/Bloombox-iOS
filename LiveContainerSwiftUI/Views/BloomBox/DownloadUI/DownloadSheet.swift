import SwiftUI
import UIKit
import Combine

@MainActor
struct BloomDownloadSheet: View {
    let jobs: [BloomDownload]
    let opening: UUID?
    let dismiss: () -> Void
    let review: (BloomDownload) -> Void
    let reveal: () -> Void
    let playable: (BloomBoxRPGGameLibrary.Game) -> Bool
    let openROM: (BloomBoxRPGGameLibrary.Game) -> Void
    let remove: (BloomDownload) -> Void

    @State private var filter = BloomDownloadFilter.all
    @State private var states: [UUID: GroupState] = [:]
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scene

    private enum GroupState: Equatable {
        case current, completed, other

        init(_ phase: BloomDownload.Phase) {
            switch phase {
            case .app, .rom: self = .completed
            case .choose: self = .current
            default: self = phase.active ? .current : .other
            }
        }
    }

    private var updates: AnyPublisher<(UUID, GroupState), Never> {
        Publishers.MergeMany(jobs.map { job in
            job.$phase.map { GroupState($0) }.removeDuplicates()
                .map { (job.id, $0) }
        }).eraseToAnyPublisher()
    }

    private func state(_ job: BloomDownload) -> GroupState {
        states[job.id] ?? GroupState(job.phase)
    }

    private var completed: [BloomDownload] { jobs.filter { state($0) == .completed } }
    private var currentCount: Int { jobs.filter { state($0) == .current }.count }
    private var filtered: [BloomDownload] {
        switch filter {
        case .all: return jobs
        case .current: return jobs.filter { state($0) == .current }
        case .completed: return completed
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            DownloadSegmentedFilter(selection: $filter)
                .padding(.horizontal, 16)
            ScrollView {
                if filtered.isEmpty {
                    DownloadEmptyState(filtered: !jobs.isEmpty)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filtered) { job in
                            LiveBloomDownloadCard(job: job, review: { review(job) }, reveal: reveal,
                                                  openROM: openROM, canPlayROM: playable, remove: { remove(job) })
                                .disabled(opening == job.id)
                                .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
            }
            Button(downloadText("Limpiar completadas", "Clear completed")) {
                for job in completed where opening != job.id { remove(job) }
            }
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 44)
            .foregroundStyle(Color(red: 216.0 / 255, green: 180.0 / 255, blue: 254.0 / 255))
            .buttonStyle(.plain)
            .disabled(!completed.contains(where: { opening != $0.id }))
            .opacity(completed.isEmpty ? 0.65 : 1)
        }
        .padding(.bottom, 4)
        .frame(maxWidth: 550)
        .foregroundStyle(.white)
        .background {
            let mask = DownloadSheetCorners()
            mask.fill(.ultraThinMaterial)
                .overlay {
                    // Dark backing preserves the label contrast even over a white Home wallpaper.
                    mask.fill(.black.opacity(reduceTransparency ? 1 : 0.45))
                }
                .overlay { mask.fill(Color.bbDownloadGlass.opacity(reduceTransparency ? 1 : 0.78)) }
                .environment(\.colorScheme, .dark)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .topLeading) {
            DownloadSheetCorners().topEdge.stroke(.white.opacity(0.24), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .offset(y: drag)
        .onReceive(updates) { id, next in
            let before = states[id]
            guard before != next else { return }
            if before != nil && next == .completed && scene == .active {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            withAnimation(reduceMotion || before == nil ? nil : .easeInOut(duration: 0.22)) { states[id] = next }
        }
        .onChange(of: jobs.map(\.id)) { ids in
            let stillHere = Set(ids)
            states = states.filter { stillHere.contains($0.key) }
        }
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        VStack(spacing: 5) {
            Capsule().fill(.white.opacity(0.28)).frame(width: 40, height: 5)
                .frame(maxWidth: .infinity, minHeight: 28)
                .accessibilityHidden(true)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BloomDownload").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(statusText).font(.subheadline).foregroundStyle(Color.bbTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: dismiss) {
                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(.white)
                        .background(Color.bbAccent.opacity(0.18), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(downloadText("Minimizar descargas", "Minimize downloads"))
            }
            .padding(.horizontal, 16)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .updating($drag) { value, offset, transaction in
                    transaction.animation = nil
                    if !reduceMotion && abs(value.translation.width) < value.translation.height {
                        offset = max(0, value.translation.height)
                    }
                }
                .onEnded { value in
                    let down = value.translation.height
                    if down > abs(value.translation.width), down > 26,
                       down > 82 || value.predictedEndTranslation.height > 130 { dismiss() }
                }
        )
    }

    private var statusText: String {
        "\(currentCount) " + downloadText("en curso", "in progress") + " · \(completed.count) " +
        (completed.count == 1 ? downloadText("completada", "completed") : downloadText("completadas", "completed"))
    }
}

struct DownloadEmptyState: View {
    var filtered = false
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray").font(.largeTitle).accessibilityHidden(true)
            Text(filtered ? downloadText("No hay descargas en este filtro", "No downloads match this filter")
                          : downloadText("Aún no hay descargas", "No downloads yet"))
                .font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.bbTextMuted)
        .padding(.horizontal, 18)
    }
}

private struct DownloadSheetCorners: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: 32, height: 32)).cgPath)
    }

    var topEdge: TopEdge { TopEdge() }

    struct TopEdge: Shape {
        func path(in rect: CGRect) -> Path {
            let r = min(32, rect.width / 2)
            return Path { p in
                p.move(to: CGPoint(x: 0.5, y: r))
                p.addQuadCurve(to: CGPoint(x: r, y: 0.5), control: CGPoint(x: 0.5, y: 0.5))
                p.addLine(to: CGPoint(x: rect.width - r, y: 0.5))
                p.addQuadCurve(to: CGPoint(x: rect.width - 0.5, y: r),
                               control: CGPoint(x: rect.width - 0.5, y: 0.5))
            }
        }
    }
}
