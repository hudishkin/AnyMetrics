import Foundation

enum GenerationCountLabel {
    static func text(_ count: Int) -> String {
        let language = Locale.current.language.languageCode?.identifier
        let value = abs(count) % 100
        let last = value % 10
        if language == "ru" {
            if last == 1, value != 11 {
                return AnyMetricsStrings.TopUp.generationsOne(count)
            }
            if (2...4).contains(last), !(12...14).contains(value) {
                return AnyMetricsStrings.TopUp.generationsFew(count)
            }
            return AnyMetricsStrings.TopUp.generationsMany(count)
        }
        if count == 1 {
            return AnyMetricsStrings.TopUp.generationsOne(count)
        }
        return AnyMetricsStrings.TopUp.generationsMany(count)
    }
}
