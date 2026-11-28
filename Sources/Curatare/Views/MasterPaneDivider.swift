// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Ana liste ile ayrıntı paneli arasındaki sürüklenebilir ayırıcı. Genişlik bir `AppSettings` alanına bağlanır,
/// böylece son boyut oturumlar arasında korunur (`HSplitView` kayıtlı genişliği geri yüklemez).
struct MasterPaneDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let defaultWidth: Double

    @State private var isDragging = false
    @State private var dragStartWidth: Double?

    /// Kayıtlı genişliği görünümün izin verdiği aralığa sıkıştırır.
    static func clamped(_ width: Double, to range: ClosedRange<Double>) -> CGFloat {
        CGFloat(min(max(width, range.lowerBound), range.upperBound))
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.65))
                .frame(width: 1)

            Rectangle()
                .fill(isDragging ? Color.accentColor : Color.clear)
                .frame(width: 3)

            Capsule()
                .fill(isDragging ? Color.accentColor : Color.secondary.opacity(0.35))
                .frame(width: 4, height: 36)
        }
        .frame(width: 9)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            // Ayırıcı sürüklenirken kendisi de kaydığı için öteleme genel koordinatta ve başlangıç genişliğine göre ölçülür.
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = dragStartWidth ?? Double(Self.clamped(width, to: range))
                    dragStartWidth = start
                    isDragging = true
                    width = Double(Self.clamped(start + value.translation.width, to: range))
                }
                .onEnded { _ in
                    isDragging = false
                    dragStartWidth = nil
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(.smooth(duration: 0.2)) {
                width = defaultWidth
            }
        }
    }
}
