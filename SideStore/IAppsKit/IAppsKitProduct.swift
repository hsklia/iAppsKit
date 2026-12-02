import Foundation

/// Consumer capabilities are build-time policy, never enabled by an incoming link.
enum IAppsKitProduct {
    static let title = "آی‌اپس کیت"
    static let website = URL(string: "https://iapps.ir")!
    static var allowsTestImport: Bool {
        #if IAPPS_KIT_TEST_IMPORT
        true
        #else
        false
        #endif
    }

    static func permitsManualFile(_ url: URL) -> Bool {
        allowsTestImport && url.isFileURL && url.pathExtension.lowercased() == "ipa"
    }

    static func remaining(_ expiry: Date, now: Date = Date()) -> String {
        let seconds = expiry.timeIntervalSince(now)
        guard seconds > 0 else { return "نیاز به تمدید" }
        if seconds < 86_400 {
            return number(Int(ceil(seconds / 3600))) + " ساعت"
        }
        return number(Int(ceil(seconds / 86_400))) + " روز"
    }

    static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func date(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.calendar = Calendar(identifier: .persian)
        formatter.dateFormat = "d MMMM، ساعت HH:mm"
        return formatter.string(from: value)
    }
}
