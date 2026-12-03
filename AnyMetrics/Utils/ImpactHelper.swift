//
//  Haptic.swift
//  AnyMetrics
//
//  Created by Simon Hudishkin on 19.06.2022.
//

import UIKit

enum ImpactHelper {

    static func success() {
        notificationGenerator.notificationOccurred(.success)
    }

    static func impactButton() {
        softGenerator.prepare()
        softGenerator.impactOccurred()
    }

    static func impactLight() {
        lightGenerator.prepare()
        lightGenerator.impactOccurred()
    }

    /// Tick while a finger moves across discrete values, such as chart days.
    static func selection() {
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }

    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()
}
