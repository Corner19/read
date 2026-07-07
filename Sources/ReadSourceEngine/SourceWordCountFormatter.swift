import Foundation

enum SourceWordCountFormatter {
    static func androidFormatted(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        guard raw.range(of: #"-?[0-9]+"#, options: .regularExpression)?.lowerBound == raw.startIndex,
              raw.range(of: #"-?[0-9]+"#, options: .regularExpression)?.upperBound == raw.endIndex,
              let words = Int64(raw),
              words > 0
        else {
            return raw
        }
        if words > 10_000 {
            let wan = (Double(words) / 10_000 * 10).rounded() / 10
            let text = wan == floor(wan) ? String(Int64(wan)) : String(format: "%.1f", wan)
            return "\(text)万字"
        }
        return "\(words)字"
    }
}
