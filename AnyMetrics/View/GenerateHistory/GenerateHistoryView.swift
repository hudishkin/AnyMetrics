import SwiftUI
import VVSI

struct GenerateHistoryView: View {

    private typealias Constants = GenerateMetricView.Constants

    @StateObject
    private var viewState: ViewState<Interactor>
    @State
    private var errorMessage: String?

    init(jobs: GenerationJobService = .shared) {
        _viewState = StateObject(wrappedValue: ViewState(Interactor(jobs: jobs)))
    }

    var body: some View {
        Group {
            if viewState.state.isLoading && viewState.state.items.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewState.state.items.isEmpty {
                Text(AnyMetricsStrings.Generate.History.empty)
                    .font(Constants.examplesFont)
                    .foregroundColor(Constants.secondaryColor)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Constants.horizontalPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(AnyMetricsStrings.Generate.history)
        .navigationBarTitleDisplayMode(.inline)
        .background(DismissNavigationSearch())
        .onAppear {
            viewState.trigger(.load)
        }
        .onReceive(viewState.notifications) { notification in
            if case .error(let message) = notification, !message.isEmpty {
                errorMessage = message
            }
        }
        .alert(AnyMetricsStrings.Common.error, isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AnyMetricsStrings.Common.ok, role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var list: some View {
        List {
            ForEach(viewState.state.visibleItems) { item in
                NavigationLink {
                    GenerateMetricView(jobID: item.id)
                } label: {
                    row(item)
                }
                .accessibilityIdentifier("generate.history.\(item.id.uuidString.lowercased())")
                .onAppear {
                    guard item.id == viewState.state.visibleItems.last?.id else { return }
                    guard viewState.state.hasMore else { return }
                    viewState.trigger(.loadMore)
                }
            }
            if viewState.state.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .refreshable {
            await refresh()
        }
    }

    private func row(_ item: Item) -> some View {
        let style = StatusStyle(item)
        return HStack(alignment: .center, spacing: 14) {
            Image(systemName: style.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(style.color)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.prompt)
                    .font(Constants.chipFont)
                    .foregroundColor(Constants.textColor)
                    .lineLimit(2)
                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .font(Constants.examplesFont)
                        .foregroundColor(Constants.secondaryColor)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(item, status: style.title))
    }

    private func accessibilityLabel(_ item: Item, status: String) -> String {
        var parts = [status, item.prompt]
        if let detail = item.detail, !detail.isEmpty, detail != status {
            parts.append(detail)
        }
        return parts.joined(separator: ". ")
    }

    @MainActor
    private func refresh() async {
        viewState.trigger(.refresh)
        while viewState.state.isRefreshing {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}

extension GenerateHistoryView {

    struct StatusStyle {
        var symbol: String
        var color: Color
        var title: String

        init(_ item: Item) {
            self.init(item.status, needsAuthorization: item.needsAuthorization)
        }

        init(_ status: BuilderAPI.JobStatus?, needsAuthorization: Bool = false) {
            let primary = GenerateMetricView.Constants.textColor
            let muted = GenerateMetricView.Constants.secondaryColor
            // Draft exists, but the source still needs a key or account — not a hard fail.
            if needsAuthorization {
                symbol = "key.fill"
                color = primary
                title = AnyMetricsStrings.Generate.History.Status.authRequired
                return
            }
            switch status {
            case .queued:
                symbol = "clock"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.queued
            case .running:
                symbol = "arrow.triangle.2.circlepath"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.running
            case .needsInput:
                // Question for the user, not a generic chat bubble.
                symbol = "questionmark.bubble"
                color = primary
                title = AnyMetricsStrings.Generate.History.Status.needsInput
            case .completed:
                symbol = "checkmark.circle.fill"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.completed
            case .failed:
                symbol = "xmark.circle.fill"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.failed
            case .cancelled:
                symbol = "stop.circle"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.cancelled
            case .none:
                symbol = "circle"
                color = muted
                title = AnyMetricsStrings.Generate.History.Status.queued
            }
        }
    }
}
