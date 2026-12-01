import SwiftUI
import UIKit

/// Horizontal index-based pager. `selection` updates only after a swipe settles,
/// or immediately when the parent writes a new value (chip / programmatic jump).
struct IndexedPager<Page: View>: View {
    let pageCount: Int
    @Binding var selection: Int
    var animatesAdjacentJumps: Bool = true
    @ViewBuilder var content: (Int) -> Page

    var body: some View {
        IndexedPagerRepresentable(
            pageCount: pageCount,
            selection: $selection,
            animatesAdjacentJumps: animatesAdjacentJumps,
            content: content
        )
    }
}

// MARK: - Representable

private struct IndexedPagerRepresentable<Page: View>: UIViewControllerRepresentable {
    var pageCount: Int
    @Binding var selection: Int
    var animatesAdjacentJumps: Bool
    var content: (Int) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: nil
        )
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear
        context.coordinator.attach(to: pager)
        context.coordinator.apply(
            pageCount: pageCount,
            selection: $selection,
            selectionValue: selection,
            animatesAdjacentJumps: animatesAdjacentJumps,
            content: content,
            forceJump: true
        )
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.apply(
            pageCount: pageCount,
            selection: $selection,
            selectionValue: selection,
            animatesAdjacentJumps: animatesAdjacentJumps,
            content: content,
            forceJump: false
        )
    }
}

// MARK: - Coordinator

private extension IndexedPagerRepresentable {

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        private var selection: Binding<Int>
        private weak var pager: UIPageViewController?

        private var pageCount = 0
        private var animatesAdjacentJumps = true
        private var content: ((Int) -> Page)?
        private var displayedIndex = 0
        private var isTransitioning = false
        /// Hosting controllers for current ± 1 only.
        private var pool: [Int: IndexedHostingController] = [:]

        init(selection: Binding<Int>) {
            self.selection = selection
        }

        func attach(to pager: UIPageViewController) {
            self.pager = pager
        }

        func apply(
            pageCount: Int,
            selection: Binding<Int>,
            selectionValue: Int,
            animatesAdjacentJumps: Bool,
            content: @escaping (Int) -> Page,
            forceJump: Bool
        ) {
            self.selection = selection
            self.pageCount = pageCount
            self.animatesAdjacentJumps = animatesAdjacentJumps
            self.content = content

            let clamped: Int
            if pageCount <= 0 {
                clamped = 0
            } else {
                clamped = min(max(selectionValue, 0), pageCount - 1)
            }

            refreshPooledRootViews()

            guard let pager else { return }

            if pageCount <= 0 {
                pager.setViewControllers([UIViewController()], direction: .forward, animated: false)
                pool.removeAll()
                displayedIndex = 0
                return
            }

            if forceJump || (!isTransitioning && displayedIndex != clamped) {
                jump(to: clamped, in: pager, animated: !forceJump && abs(clamped - displayedIndex) == 1)
            }
        }

        private func refreshPooledRootViews() {
            guard let content else { return }
            for (index, host) in pool {
                guard (0..<pageCount).contains(index) else { continue }
                host.rootView = AnyView(content(index))
            }
        }

        private func makePage(_ index: Int) -> IndexedHostingController? {
            guard (0..<pageCount).contains(index), let content else { return nil }
            if let existing = pool[index] {
                existing.rootView = AnyView(content(index))
                return existing
            }
            let host = IndexedHostingController(index: index, rootView: AnyView(content(index)))
            pool[index] = host
            return host
        }

        private func jump(to index: Int, in pager: UIPageViewController, animated: Bool) {
            guard let page = makePage(index) else { return }
            let direction: UIPageViewController.NavigationDirection =
                index >= displayedIndex ? .forward : .reverse
            let shouldAnimate = animated && animatesAdjacentJumps
            isTransitioning = shouldAnimate
            pager.setViewControllers([page], direction: direction, animated: shouldAnimate) { [weak self] _ in
                guard let self else { return }
                self.isTransitioning = false
                self.displayedIndex = index
                self.prunePool(around: index)
            }
            if !shouldAnimate {
                displayedIndex = index
                prunePool(around: index)
            }
        }

        private func prunePool(around index: Int) {
            let keep = Set([index - 1, index, index + 1].filter { (0..<pageCount).contains($0) })
            for key in pool.keys where !keep.contains(key) {
                pool[key] = nil
            }
            // Warm neighbors so the next swipe already has hosting controllers.
            _ = makePage(index - 1)
            _ = makePage(index + 1)
        }

        // MARK: DataSource

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? IndexedHostingController else { return nil }
            return makePage(host.index - 1)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? IndexedHostingController else { return nil }
            return makePage(host.index + 1)
        }

        // MARK: Delegate

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isTransitioning = true
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isTransitioning = false
            guard completed,
                  let visible = pageViewController.viewControllers?.first as? IndexedHostingController
            else { return }
            displayedIndex = visible.index
            prunePool(around: visible.index)
            if selection.wrappedValue != visible.index {
                selection.wrappedValue = visible.index
            }
        }
    }
}

// MARK: - Hosting page

private final class IndexedHostingController: UIHostingController<AnyView> {
    let index: Int

    init(index: Int, rootView: AnyView) {
        self.index = index
        super.init(rootView: rootView)
        view.backgroundColor = .clear
        view.clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
