import Foundation

extension LoginChecks {
    static func verifyDelivery() async throws {
        let sms = BloomSignAuthHandler.deliveryLabels(preferred: .sms)
        precondition(sms.count == 3)
        precondition(sms[0] == "Dispositivos Apple / Apple Devices")
        precondition(sms[1] == "Mensaje de texto (SMS) (recomendado) / Text Message (SMS) (Recommended)")
        precondition(sms[2] == "Llamada telefónica / Phone Call")
        let devices = BloomSignAuthHandler.deliveryLabels(preferred: .trustedDevice)
        precondition(devices[0].contains("(Recommended)") && !devices[1].contains("Recommended"))
        let voice = BloomSignAuthHandler.deliveryLabels(preferred: .voice)
        precondition(voice[2].contains("(Recommended)") && voice[2].contains("recomendado"))

        final class Script: @unchecked Sendable {
            var replies: [String]
            var kinds: [String] = []
            var labels: [[String]] = []
            var preferred: [Int?] = []
            init(_ replies: [String]) { self.replies = replies }
        }

        func handler(_ script: Script) -> BloomSignAuthHandler {
            BloomSignAuthHandler { json, reply in
                let prompt = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
                script.kinds.append(prompt["kind"] as! String)
                script.labels.append(prompt["labels"] as! [String])
                script.preferred.append(prompt["preferred"] as? Int)
                guard !script.replies.isEmpty else { reply(nil); return }
                let next = script.replies.removeFirst()
                reply(next == "cancel" ? nil : "[\"\(next)\"]")
            }
        }

        let phones = [FixturePhone(id: "7", number: "••12"), FixturePhone(id: "9", number: "••34")]

        let devicesOnly = Script(["0"])
        let trusted = try await handler(devicesOnly).verificationCode(
            for: .selectDeliveryMethod(preferredMode: .trustedDevice, phoneNumbers: phones))
        guard case .requestTrustedDevice = trusted else { preconditionFailure("Apple Devices must request the trusted-device code") }
        precondition(devicesOnly.kinds == ["delivery"] && devicesOnly.preferred == [0])

        let smsPick = Script(["1", "1"])
        let smsResponse = try await handler(smsPick).verificationCode(
            for: .selectDeliveryMethod(preferredMode: .sms, phoneNumbers: phones))
        guard case .requestSMS(let smsID) = smsResponse, smsID == "9" else { preconditionFailure("SMS must use the chosen phone id") }
        precondition(smsPick.kinds == ["delivery", "delivery-phone"])
        precondition(smsPick.labels[1] == ["••12", "••34"] && smsPick.preferred[0] == 1)

        let voicePick = Script(["2"])
        let onePhone = [FixturePhone(id: "4", number: "••98")]
        let voiceResponse = try await handler(voicePick).verificationCode(
            for: .selectDeliveryMethod(preferredMode: .voice, phoneNumbers: onePhone))
        guard case .requestVoice(let voiceID) = voiceResponse, voiceID == "4" else { preconditionFailure("Phone Call must use the listed phone id") }
        precondition(voicePick.kinds == ["delivery"] && voicePick.preferred == [2])

        let emptyPhones = Script(["1"])
        let fallback = try await handler(emptyPhones).verificationCode(
            for: .selectDeliveryMethod(preferredMode: .sms, phoneNumbers: []))
        guard case .requestSMS(let emptyID) = fallback, emptyID.isEmpty else { preconditionFailure("empty phone list keeps the engine fallback") }

        let cancelled = Script(["cancel"])
        do {
            _ = try await handler(cancelled).verificationCode(
                for: .selectDeliveryMethod(preferredMode: .sms, phoneNumbers: phones))
            preconditionFailure("cancel must stop verification")
        } catch is CancellationError {}

        let codeScript = Script(["123456"])
        let code = try await handler(codeScript).verificationCode(for: .sms(phoneNumbers: onePhone, activeID: "4", error: nil))
        guard case .verificationCode(let digits) = code, digits == "123456" else { preconditionFailure("chosen method must still accept the 6-digit code") }
        precondition(codeScript.kinds == ["code"])

        print("PASS: verification method choices map to Apple Devices, SMS and phone call")
    }
}
