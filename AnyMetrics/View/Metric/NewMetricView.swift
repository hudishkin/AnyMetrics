import SwiftUI
import VVSI
import AnyMetricsShared

struct NewMetricView: View {

    @Binding
    var allowDismissed: Bool
    var formSession: MetricFormSession = .inactive
    var callback: (Metric) -> Void

    @Environment(\.presentationMode)
    var presentationMode: Binding<PresentationMode>

    var body: some View {
        NavigationStack {
            MetricFormView(
                allowDismissed: $allowDismissed,
                formSession: formSession,
                action: { metric in
                    callback(metric)
                }
            )
            .navigationTitle(AnyMetricsStrings.Addmetric.titleNew)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(AnyMetricsStrings.Common.close) {
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
        .interactiveDismissDisabled(true)
    }
}

#if DEBUG

struct NewMetricView_Previews: PreviewProvider {
    static var previews: some View {
        NewMetricView(
            allowDismissed: .constant(true),
            callback: { _ in }
        )
        .environmentObject(ViewState(MainView.Interactor()))
        .preferredColorScheme(.dark)
    }
}
#endif
