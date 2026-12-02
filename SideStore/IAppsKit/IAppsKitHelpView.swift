import SwiftUI

/// Small consumer help surface; app rows and operations remain in MyAppsViewController.
struct IAppsKitHelpView: View {
    @State private var connected = false
    @State private var connecting = false
    @State private var connectionFailed = false
    @State private var credits = false
    private func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "IRANSansX-Bold" : "IRANSansX-Regular", size: size, relativeTo: .body)
    }
    private var account: String {
        guard let email = AuthManager.shared.currentAppleID, let index = email.firstIndex(of: "@") else { return "حسابی ثبت نشده است" }
        return String(email.prefix(2)) + "•••" + String(email[index...])
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 13) {
                        Image("IAppsKitBrand").resizable().frame(width: 50, height: 50).cornerRadius(13)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(IAppsKitProduct.title).font(font(21, bold: true))
                            Text("همراه اپ‌های شما").foregroundColor(.secondary)
                        }
                    }.padding(.vertical, 10)
                }
                Section("حساب ثبت‌شده") {
                    Text(account).font(.system(size: 15))
                        .environment(\.layoutDirection, .leftToRight)
                    Text("نصب و تمدید با همین حساب انجام می‌شود.")
                        .foregroundColor(.secondary)
                }
                Section("اتصال برای نصب و تمدید") {
                    SwiftUI.Label(connected ? "اتصال محلی برقرار است" : "اتصال محلی را بررسی کنید",
                                  systemImage: connected ? "checkmark.shield.fill" : "network")
                    Text("اتصال محلیِ اپ همراه و اینترنت باید هنگام نصب و تمدید برقرار باشند.")
                        .foregroundColor(.secondary)
                    SwiftUI.Button {
                        connecting = true; connectionFailed = false
                        Task { @MainActor in
                            defer { connecting = false }
                            do {
                                try await IAppsKitCompanion.shared.ensureConnected()
                                try await IAppsKitBootstrap.shared.restoreIfNeeded()
                                connected = true
                            } catch { connected = false; connectionFailed = true }
                        }
                    } label: {
                        HStack { if connecting { SwiftUI.ProgressView() }; Text(connecting ? "در انتظار اتصال…" : "برقراری اتصال") }
                    }.disabled(connecting)
                    if connectionFailed {
                        Text("در اپ همراه، اتصال را روشن کنید و به کیت برگردید.")
                            .foregroundColor(.orange)
                    }
                }
                Section("تمدید اعتبار") {
                    Text("در «اپ‌های من»، دکمهٔ اعتبار کنار هر اپ را بزنید. برای تمدید همه، «تمدید همه» را انتخاب کنید.")
                    Text("برای دیدن تاریخ دقیق اعتبار و آخرین تمدید، روی اپ نگه دارید و «اطلاعات» را باز کنید.")
                    Text("تمدید خودکار هنوز در این نسخه آماده نیست. پیش از پایان اعتبار، اپ‌ها و خودِ کیت را تمدید کنید.")
                        .foregroundColor(.secondary)
                }
                Section("راهنما") {
                    Link("بازکردن راه‌اندازی در اپ همراه", destination: URL(string: "meloharbor://kit")!)
                    Link("رفتن به آی‌اپس", destination: IAppsKitProduct.website)
                }
                Section("درباره") {
                    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
                    Text("نسخهٔ \(version) · ساخت \(build)").foregroundColor(.secondary)
                    SwiftUI.Button("نرم‌افزار متن‌باز و مجوزها") { credits.toggle() }
                    if credits {
                        Text("با استفاده از SideStore و کتابخانه‌های متن‌باز توسعه یافته است. حقوق پدیدآورندگان و مجوز GPLv3 محفوظ است.")
                        Link("سورس، مجوزها و مشارکت‌کنندگان", destination: URL(string: "https://github.com/hsklia/iAppsKit")!)
                    }
                }
                if IAppsKitProduct.allowsTestImport {
                    Section { Text("ورود فایل IPA فقط در نسخهٔ آزمایشی در دسترس است.").foregroundColor(.secondary) }
                }
            }
            .listStyle(.insetGrouped).font(font(14))
            .navigationTitle("حساب و راهنما")
            .task {
                #if !targetEnvironment(simulator)
                if case .success(true) = await isMinimuxerReady() { connected = true }
                #endif
            }
        }
        .navigationViewStyle(.stack).tint(.blue)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "fa_IR"))
    }
}

@MainActor enum IAppsKitAppInfo {
    static func present(_ app: InstalledApp, from presenter: UIViewController) {
        let text = "نسخهٔ \(app.localizedVersion)\n\nمعتبر تا \(IAppsKitProduct.date(app.expirationDate))\n\nآخرین تمدید: \(IAppsKitProduct.date(app.refreshedDate))"
        let alert = UIAlertController(title: app.name, message: text, preferredStyle: .alert)
        alert.view.semanticContentAttribute = .forceRightToLeft
        alert.addAction(UIAlertAction(title: "بستن", style: .cancel))
        presenter.present(alert, animated: true)
    }
}
