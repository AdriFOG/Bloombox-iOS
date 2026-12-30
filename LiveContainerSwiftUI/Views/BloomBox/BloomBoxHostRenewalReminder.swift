import Foundation
import SwiftUI
import UserNotifications

/// The system delivers these local alerts even if BloomBox is not running.
/// Never signs, accesses credentials, changes VPN settings or infers success
/// from an attempted renewal. The embedded profile wins over published data.
@MainActor
final class BloomBoxHostRenewalReminder: ObservableObject {
    static let shared = BloomBoxHostRenewalReminder()
    @Published var openRequested = false
    private let defaults = UserDefaults.standard
    private let scheduledKey = "BloomBoxHostRenewal72h.scheduledExpiry"
    private var synchronizing = false
    private var synchronizeAgain = false
    private var lastOpenedNotification: String?

    func open(from response: UNNotificationResponse) {
        let notification = response.notification
        let id = notification.request.identifier
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              id == BloomBoxHostRenewalReminderPolicy.realID || id == BloomBoxHostRenewalReminderPolicy.demoID else { return }
        // Scene connection options and the notification delegate can both
        // deliver the same cold-launch tap.
        let key = id + ":" + String(notification.date.timeIntervalSinceReferenceDate)
        guard lastOpenedNotification != key else { return }
        lastOpenedNotification = key
        openRequested = true
    }

    static func text(_ es: String, _ en: String, _ pt: String) -> String {
        BloomBoxL10n.isBrazilianPortuguese ? pt : (BloomBoxL10n.isEnglish ? en : es)
    }

    var installedExpiry: Date? { installedProfile()?.expiry }

    private func installedProfile() -> (creation: Date, expiry: Date)? {
        guard let bundle = Bundle.main.bundleIdentifier,
              let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let count = info.fileSize, count > 0, count <= 4 * 1024 * 1024,
              let data = try? Data(contentsOf: url), let profile = BloomBoxRAMValidation.profile(from: data),
              let entitlements = profile["Entitlements"] as? [String: Any],
              let identifier = entitlements["application-identifier"] as? String,
              let separator = identifier.firstIndex(of: "."),
              String(identifier[identifier.index(after: separator)...]) == bundle,
              let creation = profile["CreationDate"] as? Date, let expiry = profile["ExpirationDate"] as? Date,
              creation.timeIntervalSinceReferenceDate.isFinite, expiry.timeIntervalSinceReferenceDate.isFinite,
              creation <= Date().addingTimeInterval(300), creation < expiry else { return nil }
        return (creation, expiry)
    }

    private func content(demo: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let title = Self.text("Renueva BloomBox", "Renew BloomBox", "Renove o BloomBox")
        content.title = demo ? Self.text("Prueba · ", "Test · ", "Teste · ") + title : title
        content.body = Self.text(
            "Activa tu VPN y toca aquí para renovar la firma de BloomBox antes de que deje de abrir.",
            "Turn on your VPN and tap here to renew BloomBox’s signature before it stops opening.",
            "Ative sua VPN e toque aqui para renovar a assinatura do BloomBox antes que ele deixe de abrir.")
        content.sound = .default
        return content
    }

    func synchronize() async {
        if synchronizing { synchronizeAgain = true; return }
        synchronizing = true
        defer { synchronizing = false }
        repeat {
            synchronizeAgain = false
            await reconcile()
        } while synchronizeAgain && !Task.isCancelled
    }

    private func reconcile() async {
        let center = UNUserNotificationCenter.current()
        let id = BloomBoxHostRenewalReminderPolicy.realID
        guard BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.alertsKey) else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
            defaults.removeObject(forKey: scheduledKey)
            return
        }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        // Keep previous alerts if evidence is temporarily unavailable. Never
        // substitute the earliest companion app's expiration.
        let profile = installedProfile()
        let expiry = profile?.expiry ?? SideStoreWidgetDates.readPublishedApps()
            .flatMap { BloomBoxHostRenewalReminderPolicy.host(in: $0, currentBundle: Bundle.main.bundleIdentifier) }?.expiration
        guard let expiry else { return }
        let now = Date()
        guard let deadline = BloomBoxHostRenewalReminderPolicy.deadline(creation: profile?.creation, expiry: expiry, now: now) else {
            return
        }
        let previous = defaults.object(forKey: scheduledKey) as? Date
        let pending = await center.pendingNotificationRequests()
        // Resynchronize an actually changed signing date, not every foreground.
        // Recreate a future alert if it was cleared; don't spam after it fired.
        let nextContent = content(demo: false)
        if previous == expiry, let request = pending.first(where: { $0.identifier == id }),
           request.content.title == nextContent.title && request.content.body == nextContent.body { return }
        guard BloomBoxHostRenewalReminderPolicy.shouldSchedule(
            deadline: deadline, expiry: expiry, scheduledExpiry: previous, now: Date()) else { return }
        guard !Task.isCancelled, BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.alertsKey) else { return }
        // Identical identifiers replace pending requests atomically. The old
        // request remains useful if adding the replacement fails.
        if previous != expiry { center.removeDeliveredNotifications(withIdentifiers: [id]) }
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: nextContent,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)))
            defaults.set(expiry, forKey: scheduledKey)
        } catch {
            NSLog("[BloomBox renewal reminder] Could not schedule local notification")
        }
    }

    /// Explicit test only. Uses a separate identifier, never touches evidence
    /// or the real alert and never starts the signing pipeline.
    func demo() async -> String {
        let center = UNUserNotificationCenter.current()
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            settings = await center.notificationSettings()
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return Self.text("Activa las notificaciones de BloomBox en Ajustes del iPhone.",
                             "Enable BloomBox notifications in iPhone Settings.",
                             "Ative as notificações do BloomBox nos Ajustes do iPhone.")
        }
        do {
            try await center.add(UNNotificationRequest(identifier: BloomBoxHostRenewalReminderPolicy.demoID,
                content: content(demo: true),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
            return Self.text("Aviso de prueba programado en 5 segundos. Puedes salir de BloomBox.",
                             "Test notification scheduled in 5 seconds. You can leave BloomBox.",
                             "Notificação de teste agendada para 5 segundos. Você pode sair do BloomBox.")
        } catch {
            return Self.text("No se pudo programar la prueba.", "Could not schedule the test.", "Não foi possível agendar o teste.")
        }
    }
}
