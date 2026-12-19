import SwiftUI

/// Rows that can be dragged into a new order by their handle, inside a scrolling page.
/// Dragging works from the row heights alone, so rows of different heights never flicker.
struct ReorderStack<Item, Row: View>: View {
    let items: [Item]
    let id: (Item) -> UUID
    let name: (Item) -> String
    /// True while a row is being dragged, so the page can stop scrolling.
    @Binding var dragging: Bool
    let moved: ([UUID]) -> Void
    @ViewBuilder let row: (_ item: Item, _ index: Int, _ handle: DragHandle) -> Row

    /// The order on screen while dragging, and until the new order comes back.
    @State private var draft: [UUID]?
    @State private var active: UUID?
    @State private var center: CGFloat = 0
    @State private var grab: CGFloat = 0
    @State private var heights: [UUID: CGFloat] = [:]
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    private var ids: [UUID] { items.map(id) }
    private var order: [UUID] { draft.flatMap { Set($0) == Set(ids) ? $0 : nil } ?? ids }

    var body: some View {
        let shown = order
        let byID = Dictionary(items.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element) { index, key in
                if let item = byID[key] {
                    let lifted = active == key
                    row(item, index, DragHandle(name: name(item), gesture: drag(key),
                                                up: index > 0 ? { step(key, -1) } : nil,
                                                down: index < shown.count - 1 ? { step(key, 1) } : nil))
                        .background {
                            if lifted {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface)
                                    .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.brassEdge, lineWidth: 1))
                                    .padding(.horizontal, 6)
                            }
                        }
                        .offset(y: lifted ? center - middle(of: key, in: shown) : 0)
                        .background(GeometryReader { Color.clear.preference(key: RowHeights.self, value: [key: $0.size.height]) })
                        .zIndex(lifted ? 1 : 0)
                }
            }
        }
        .onPreferenceChange(RowHeights.self) { new in heights = new }
        .coordinateSpace(name: space)
        .onChange(of: ids) { draft = nil }
        .onChange(of: touching) { if !touching { drop() } }
        .sensoryFeedback(.impact(weight: .light), trigger: active) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: draft) { _, new in new != nil }
    }

    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }

    private func height(_ key: UUID) -> CGFloat { heights[key] ?? 60 }

    private func middle(of key: UUID, in order: [UUID]) -> CGFloat {
        order.prefix { $0 != key }.reduce(0) { $0 + height($1) } + height(key) / 2
    }

    private func drag(_ key: UUID) -> AnyGesture<Void> {
        AnyGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if active == nil {
                    let now = order
                    draft = now
                    grab = value.startLocation.y - middle(of: key, in: now)
                    center = middle(of: key, in: now)
                    dragging = true
                    withAnimation(motion) { active = key }
                }
                guard active == key else { return }
                center = value.location.y - grab
                let next = reordered(key)
                if next != draft { withAnimation(motion) { draft = next } }
            }
            .map { _ in })
    }

    /// Where the dragged row belongs: after every row whose middle it has passed.
    private func reordered(_ key: UUID) -> [UUID] {
        let now = order
        guard let from = now.firstIndex(of: key) else { return now }
        var others = now
        others.remove(at: from)
        var top: CGFloat = 0
        var index = 0
        for (position, other) in others.enumerated() {
            let shift = position >= from ? height(key) : 0
            if top + height(other) / 2 + shift < center { index = position + 1 }
            top += height(other)
        }
        others.insert(key, at: index)
        return others
    }

    private func drop() {
        guard active != nil else { return }
        let result = order
        withAnimation(motion) { active = nil }
        dragging = false
        if result == ids { draft = nil } else { moved(result) }
    }

    /// Move one place, for VoiceOver.
    private func step(_ key: UUID, _ by: Int) {
        var now = order
        guard let from = now.firstIndex(of: key), now.indices.contains(from + by) else { return }
        now.swapAt(from, from + by)
        moved(now)
    }
}

private struct RowHeights: PreferenceKey {
    static let defaultValue: [UUID: CGFloat] = [:]
    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The three-line grip. Hold it and drag to move the row.
struct DragHandle: View {
    let name: String
    let gesture: AnyGesture<Void>
    var up: (() -> Void)?
    var down: (() -> Void)?

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Theme.quiet)
            .frame(width: 40, height: 48)
            .contentShape(Rectangle())
            .highPriorityGesture(gesture)
            .accessibilityElement()
            .accessibilityLabel("Move \(name)")
            .accessibilityHint("Hold and drag to change the order")
            .accessibilityAddTraits(.isButton)
            .accessibilityActions {
                if let up { Button("Move up", action: up) }
                if let down { Button("Move down", action: down) }
            }
    }
}
