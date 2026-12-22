import SwiftUI
import UIKit
import Highlightr
import AnyMetricsShared

struct CodeView: UIViewRepresentable {

    enum CodeType: String {
        case json, html
    }

    @Binding var code: String
    @Binding var codeType: CodeType
    var onSelectParseRule: ((String) -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectParseRule: onSelectParseRule)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = onSelectParseRule == nil
        textView.backgroundColor = .systemGroupedBackground
        textView.textContainer.lineFragmentPadding = 20
        textView.delegate = context.coordinator

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        textView.addGestureRecognizer(tap)
        context.coordinator.tap = tap
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelectParseRule = onSelectParseRule
        let selectable = onSelectParseRule != nil
        let theme = colorScheme == .dark ? "atelier-cave-dark" : "atelier-cave-light"
        guard coordinator.storedCode != code || coordinator.codeType != codeType ||
                coordinator.theme != theme || coordinator.tap?.isEnabled != selectable else { return }

        coordinator.tap?.isEnabled = selectable
        uiView.isSelectable = !selectable
        coordinator.storedCode = code
        coordinator.codeType = codeType
        if coordinator.theme != theme {
            coordinator.theme = theme
            coordinator.highlightr?.setTheme(to: theme)
        }
        coordinator.tapTargets = selectable
            ? ParseRulePathBuilder.tapTargets(in: code, type: contentType(for: codeType)) : []
        coordinator.render(code, type: codeType, in: uiView)
    }

    private func contentType(for codeType: CodeType) -> ParseRulePathBuilder.ContentType {
        switch codeType {
        case .json:
            return .json
        case .html:
            return .html
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onSelectParseRule: ((String) -> Void)?
        var tapTargets: [ParseRulePathBuilder.TapTarget] = []
        lazy var highlightr = Highlightr()
        weak var tap: UITapGestureRecognizer?
        var codeType: CodeType?
        var theme: String?
        var storedCode = ""
        var selectedRange: NSRange?
        var clearSelection: DispatchWorkItem?

        init(onSelectParseRule: ((String) -> Void)?) {
            self.onSelectParseRule = onSelectParseRule
            super.init()
        }

        func render(_ code: String, type: CodeType, in textView: UITextView) {
            clearSelection?.cancel()
            selectedRange = nil
            let highlighted = highlightr?.highlight(code, as: type.rawValue)
            let base = NSMutableAttributedString(attributedString: highlighted ?? NSAttributedString(string: code))
            if onSelectParseRule != nil {
                let underlineColor = UIColor.tintColor.withAlphaComponent(0.55)
                let underlineStyle = NSUnderlineStyle.single.union(.patternDot).rawValue

                for target in tapTargets {
                    let range = target.range
                    guard range.location != NSNotFound,
                          NSMaxRange(range) <= base.length else { continue }

                    base.addAttributes([
                        .underlineStyle: underlineStyle,
                        .underlineColor: underlineColor
                    ], range: range)
                }
            }

            textView.attributedText = base
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let textView = gesture.view as? UITextView,
                  let onSelectParseRule else { return }

            let point = gesture.location(in: textView)
            guard let position = textView.closestPosition(to: point) else { return }

            let location = textView.offset(from: textView.beginningOfDocument, to: position)
            guard let target = ParseRulePathBuilder.tapTarget(at: location, in: tapTargets) else { return }

            guard NSMaxRange(target.range) <= textView.textStorage.length else { return }
            clearSelection?.cancel()
            if let selectedRange {
                textView.textStorage.removeAttribute(.backgroundColor, range: selectedRange)
            }
            selectedRange = target.range
            textView.textStorage.addAttribute(
                .backgroundColor, value: UIColor.tintColor.withAlphaComponent(0.22), range: target.range
            )

            ImpactHelper.impactLight()
            onSelectParseRule(target.parseRule)

            let work = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView, let range = self.selectedRange else { return }
                textView.textStorage.removeAttribute(.backgroundColor, range: range)
                self.selectedRange = nil
            }
            clearSelection = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }
}
