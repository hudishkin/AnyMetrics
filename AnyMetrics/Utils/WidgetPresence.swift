import Foundation
import WidgetKit

enum WidgetPresence {
    /// True when at least one configured widget has this metric selected.
    static func isEnabled(for metricId: UUID, completion: @escaping (Bool) -> Void) {
        WidgetCenter.shared.getCurrentConfigurations { result in
            guard case .success(let widgets) = result else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let enabled = widgets.contains { info in
                let intent = info.configuration as? ConfigurationIntent
                return intent?.dataSourceType?.identifier.flatMap(UUID.init(uuidString:)) == metricId
            }
            DispatchQueue.main.async { completion(enabled) }
        }
    }
}
