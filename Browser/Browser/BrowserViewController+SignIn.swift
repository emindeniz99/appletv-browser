//
//  BrowserViewController+SignIn.swift
//  Browser
//
//  A site's HTTP sign-in prompt and the screen for a certificate that failed its check
//  (`HTTPSignIn`, `CertificateProblem`; docs/engine.md, "Sign-in and certificates"). Before
//  2026-11-08 the browser had neither: a protected site showed its 401 text, and a bad
//  certificate a short toast over a blank tab (docs/bugs/2026-11-08-http-sign-in-errors.md).
//

import BrowserCore
import UIKit

extension BrowserViewController {
    /// Asks for a user name and password with the TV keyboard. Only for the tab on screen with
    /// nothing over it; otherwise the load goes on without credentials (the server's own page
    /// shows, and a reload asks again). The password is handed to WebKit for this session and
    /// this protection space only, and is never stored or logged by the browser.
    func tab(_ tab: BrowserTab, asksSignIn prompt: HTTPSignIn.Prompt, answer: OnceReply<URLCredential?>) {
        guard tab === currentTab, presentedViewController == nil else {
            if tab === currentTab {
                toast.show(
                    String(localized: "\(prompt.host) asks you to sign in. Reload the page to do it."), duration: 3)
            }
            answer.reply(nil)
            return
        }
        // tvOS cuts an alert's message after a few lines, so the most important line comes
        // first and the site's own words last (simulator, 2026-11-08).
        var lines: [String] = []
        if prompt.isRetry { lines.append(String(localized: "The user name or password was not accepted.")) }
        if !prompt.isSecure { lines.append(String(localized: "Not secure: the password is sent unencrypted.")) }
        if let realm = prompt.realm { lines.append(String(localized: "The site says: “\(realm)”")) }
        let alert = UIAlertController(
            title: String(localized: "Sign In to \(prompt.host)"), message: lines.joined(separator: "\n"),
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = String(localized: "User Name")
            field.text = prompt.user
            field.textContentType = .username
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.accessibilityIdentifier = "signIn.user"
        }
        alert.addTextField { field in
            field.placeholder = String(localized: "Password")
            field.isSecureTextEntry = true
            field.textContentType = .password
            field.accessibilityIdentifier = "signIn.password"
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in answer.reply(nil) })
        let signIn = UIAlertAction(title: String(localized: "Sign In"), style: .default) { [weak alert] _ in
            let fields = alert?.textFields ?? []
            let user = fields.first?.text ?? ""
            let password = fields.dropFirst().first?.text ?? ""
            answer.reply(URLCredential(user: user, password: password, persistence: .forSession))
        }
        alert.addAction(signIn)
        alert.preferredAction = signIn
        present(alert, animated: true)
    }

    /// Says why the page did not open: what failed and the host. Only Go Back, which leaves the
    /// tab where it was: the browser has no way to open a page whose certificate failed. A tab
    /// in the background, or one with something over it, gets a toast.
    func tab(_ tab: BrowserTab, failedCertificateCheckOf url: URL?, problem: CertificateProblem) {
        let host = URLResolver.displayHost(url)
        guard tab === currentTab, presentedViewController == nil else {
            toast.show(String(localized: "\(host) did not open: its certificate failed the check."), duration: 3)
            return
        }
        let reason: String
        switch problem {
        case .untrusted:
            reason = String(
                localized: "The certificate of \(host) is not trusted. It may be self-signed or made for another site.")
        case .unknownRoot:
            reason = String(
                localized: "The certificate of \(host) was not issued by an authority this Apple TV trusts.")
        case .expired:
            reason = String(localized: "The certificate of \(host) has expired, or the date on this Apple TV is wrong.")
        case .notYetValid:
            reason = String(
                localized: "The certificate of \(host) is not valid yet, or the date on this Apple TV is wrong.")
        case .clientCertificate:
            reason = String(localized: "\(host) asks for a client certificate, which this browser cannot send.")
        case .handshake:
            reason = String(localized: "A secure connection to \(host) could not be set up.")
        }
        let alert = UIAlertController(
            title: String(localized: "This Connection Is Not Secure"),
            message: reason + "\n\n"
                + String(localized: "The page did not open, so nothing you send can reach someone posing as the site."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Go Back"), style: .cancel))
        present(alert, animated: true)
    }
}
