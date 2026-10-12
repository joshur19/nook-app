import SwiftUI
import UIKit

/// A native segmented control whose segments are as wide as their titles
/// need (`apportionsSegmentWidthsByContent`). SwiftUI's segmented `Picker`
/// makes every segment equal, so with the four circle names the longest one
/// ("Sometimes") sat flush against the edges of its selection highlight.
struct SegmentedPicker<Value: Hashable>: UIViewRepresentable {
    @Binding var selection: Value
    let options: [Value]
    /// One per option, computed by the caller's body so label changes
    /// (custom circle names) re-render.
    let titles: [String]

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        control.apportionsSegmentWidthsByContent = true
        let coordinator = context.coordinator
        control.addAction(UIAction { action in
            guard let control = action.sender as? UISegmentedControl else { return }
            coordinator.select(control.selectedSegmentIndex)
        }, for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        let current = (0..<control.numberOfSegments).map { control.titleForSegment(at: $0) ?? "" }
        if current != titles {
            control.removeAllSegments()
            for (index, title) in titles.enumerated() {
                control.insertSegment(withTitle: title, at: index, animated: false)
            }
        }
        control.selectedSegmentIndex = options.firstIndex(of: selection) ?? UISegmentedControl.noSegment
    }

    /// The width it's offered, its own height.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(
            width: proposal.width ?? uiView.intrinsicContentSize.width,
            height: uiView.intrinsicContentSize.height
        )
    }

    final class Coordinator {
        var parent: SegmentedPicker?

        func select(_ index: Int) {
            guard let parent, parent.options.indices.contains(index) else { return }
            parent.selection = parent.options[index]
        }
    }
}
