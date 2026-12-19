import SwiftUI

enum BloomDownloadFilter: CaseIterable, Identifiable, Hashable {
    case all, current, completed
    var id: Self { self }
    var label: String {
        switch self {
        case .all: return downloadText("Todas", "All")
        case .current: return downloadText("En curso", "In progress")
        case .completed: return downloadText("Completadas", "Completed")
        }
    }
}

struct DownloadSegmentedFilter: View {
    @Binding var selection: BloomDownloadFilter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize { VStack(spacing: 2) { segments } }
            else { HStack(spacing: 2) { segments } }
        }
        .padding(.horizontal, 4)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.06)).padding(.vertical, 4)
        }
    }

    private var segments: some View {
        ForEach(BloomDownloadFilter.allCases) { filter in
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { selection = filter }
            } label: {
                Text(filter.label).font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(selection == filter ? Color.bbAccent : .clear, in: RoundedRectangle(cornerRadius: 11))
                    .foregroundStyle(selection == filter ? Color.bbOnAccent : .white)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection == filter ? [.isSelected] : [])
        }
    }
}
