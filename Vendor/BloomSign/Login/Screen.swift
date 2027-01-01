// Appended to AuthenticationViewController. Keep the original fields, activity
// indicator, credential callback and code entry. Don't read fields in preflight.
private extension AuthenticationViewController {
    func bbStopCheck() {
        bbChecking?.cancel()
        bbResolve(nil)
    }

    func bbResolve(_ index: Int?) {
        guard let reply = bbChoice else { return }
        bbChoice = nil
        if let index { reply.resume(returning: index) }
        else { reply.resume(throwing: CancellationError()) }
    }

    func bbOptions(_ message: String, _ labels: [String]) async throws -> Int {
        for _ in 0..<6 where presentedViewController is UIAlertController {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        try Task.checkCancellation()
        guard viewIfLoaded?.window != nil, presentedViewController == nil else { throw CancellationError() }
        return try await withCheckedThrowingContinuation { reply in
            bbChoice = reply
            let alert = UIAlertController(title: "Anisette", message: message, preferredStyle: .alert)
            for (index, label) in labels.enumerated() {
                alert.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                    self?.bbResolve(index)
                })
            }
            let language = Locale.preferredLanguages.first ?? "en"
            let cancel = language.hasPrefix("es") || language.hasPrefix("pt") ? "Cancelar" : "Cancel"
            alert.addAction(UIAlertAction(title: cancel, style: .cancel) { [weak self] _ in self?.bbResolve(nil) })
            present(alert, animated: true)
        }
    }

    @IBAction func authenticate() {
        guard bbChecking == nil, signInButton.isEnabled, !signInButton.isIndicatingActivity else { return }
        bbLoginPermit = nil
        signInButton.isIndicatingActivity = true
        bbChecking = Task { @MainActor in
            defer { bbChecking = nil }
            do {
                bbLoginPermit = try await BBLoginPreflight.prepare(check: {
                    guard self.viewIfLoaded?.window != nil, !self.isBeingDismissed,
                          self.navigationController?.isBeingDismissed != true else { throw CancellationError() }
                }, choose: self.bbOptions)
                try Task.checkCancellation()
                signInButton.isIndicatingActivity = false
                bbSubmit()
            } catch {
                signInButton.isIndicatingActivity = false
                guard !Task.isCancelled, viewIfLoaded?.window != nil, var notice = error as? BBLoginNotice else { return }
                notice.check = .failed
                BBAnisetteDiag.log("sidestore-toast", shown: notice.code)
                let toast = ToastView(error: (notice as NSError).withLocalizedTitle("Anisette"))
                toast.show(in: self)
                toastView = toast
            }
        }
    }
}
