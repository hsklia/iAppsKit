import Foundation

struct KitRenewalReport: Codable, Equatable {
    enum Outcome: String, Codable {
        case running, renewed, upToDate, partial, connectionRequired, accountRequired
        case locked, interrupted, failed
    }
    enum Origin: String, Codable { case background, shortcut }
    var started: Date
    var finished: Date?
    var origin: Origin
    var outcome: Outcome
    var renewed = 0
    var failed = 0
}

struct KitRenewalStatus: Codable {
    var schema = 1
    var enabled: Bool
    var report: KitRenewalReport?
    var requestedAfter: Date?
    var schedulingUnavailable: Bool
}

enum KitRenewalPolicy {
    static let window: TimeInterval = 4 * 24 * 60 * 60
    static let minimumInterval: TimeInterval = 6 * 60 * 60

    static func needsRefresh(expiry: Date, refreshed: Date, now: Date) -> Bool {
        expiry.timeIntervalSince(now) <= window && now.timeIntervalSince(refreshed) >= minimumInterval
    }

    /// A requested earliest date is never an assertion that iOS will run then.
    static func nextRequest(now: Date, earliestExpiry: Date?, failures: Int) -> Date {
        if failures > 0 {
            let delay = min(6 * 60 * 60, 15 * 60 * pow(2, Double(min(5, failures - 1))))
            return now.addingTimeInterval(delay)
        }
        let untilWindow = (earliestExpiry?.timeIntervalSince(now) ?? window) - window
        return now.addingTimeInterval(min(24 * 60 * 60, max(minimumInterval, untilWindow)))
    }

    static func advanced(before: Date, after: Date, now: Date) -> Bool {
        after > before && after > now
    }
}

extension KitRenewalReport {
    var message: String {
        switch outcome {
        case .running: return "در حال بررسی و تمدید اعتبار…"
        case .renewed: return "اعتبار \(IAppsKitProduct.number(renewed)) اپ تمدید و روی دستگاه تأیید شد."
        case .upToDate: return "اعتبار اپ‌ها بررسی شد؛ فعلاً به تمدید تازه نیاز نیست."
        case .partial: return "بخشی از اپ‌ها تمدید نشدند. کیت را باز کنید و اعتبار اپ‌ها را بررسی کنید."
        case .connectionRequired: return "اتصال محلی برقرار نبود؛ تمدید انجام نشد. اتصال اپ همراه را روشن کنید."
        case .accountRequired: return "ورود دوباره به حساب اپل لازم است؛ کیت را باز کنید."
        case .locked: return "اطلاعات امن در دسترس نبود؛ پس از بازکردن قفل دوباره تلاش می‌شود."
        case .interrupted: return "فرصت اجرا پایان یافت یا عملیات متوقف شد؛ موفقیت تمدید تأیید نشد."
        case .failed: return "تمدید کامل نشد؛ اتصال و حساب اپل را داخل کیت بررسی کنید."
        }
    }
}
