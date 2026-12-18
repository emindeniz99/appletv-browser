//
//  BrowserViewController+SignIn.swift
//  Browser
//
//  A site's HTTP sign-in prompt and the screen for a certificate that failed its check
//  (`HTTPSignIn`, `CertificateProblem`; docs/engine.md, "Sign-in and certificates"). Before
//  2026-11-08 the browser had neither: a protected site showed its 401 text, and a bad
//  certificate a short toast over a blank tab (docs/bugs/2026-11-08-http-sign-in-errors.md).
//  Visit This Website Anyway (C24, 2026-12-18) sits behind Show Details on that screen
//  (`CertificateExceptions`, `CertificateSession`).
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
                    String(localized: "\(prompt.host) asks you to sign in. Reload the page to do it."))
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

    /// Says why the page did not open: what failed and the host. Go Back leaves the tab where it
    /// was. Where Visit This Website Anyway may be offered (`CertificateExceptions.refusal`: a
    /// normal tab, HTTPS-Only off, a certificate problem with the certificate named, a host not
    /// known to use HSTS), Show Details leads to it, so opening the page takes two presses past
    /// Go Back, which has the focus on both screens. A tab in the background, or one with
    /// something over it, gets a toast.
    func tab(
        _ tab: BrowserTab, failedCertificateCheckOf url: URL?, problem: CertificateProblem,
        certificate: ServerCertificate?
    ) {
        let host = URLResolver.displayHost(url)
        guard tab === currentTab, presentedViewController == nil else {
            toast.show(String(localized: "\(host) did not open: its certificate failed the check."))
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
        Task { [weak self, weak tab] in
            let offered = await Self.offersVisitAnyway(
                url: url, problem: problem, certificate: certificate, isPrivate: tab?.isPrivate ?? true)
            guard let self, let tab, tab === currentTab, presentedViewController == nil else { return }
            let alert = UIAlertController(
                title: String(localized: "This Connection Is Not Secure"),
                message: reason + "\n\n"
                    + String(
                        localized: "The page did not open, so nothing you send can reach someone posing as the site."),
                preferredStyle: .alert)
            let goBack = UIAlertAction(title: String(localized: "Go Back"), style: .cancel)
            alert.addAction(goBack)
            if offered, let url, let certificate {
                alert.addAction(
                    UIAlertAction(title: String(localized: "Show Details"), style: .default) {
                        [weak self, weak tab] _ in
                        guard let self, let tab else { return }
                        confirmVisitAnyway(url, certificate: certificate, in: tab)
                    })
            }
            alert.preferredAction = goBack
            present(alert, animated: true)
        }
    }

    /// Whether Visit This Website Anyway may be offered; the HSTS check runs only when nothing
    /// else refuses. The reason for a refusal goes to the log, without the host.
    private static func offersVisitAnyway(
        url: URL?, problem: CertificateProblem, certificate: ServerCertificate?, isPrivate: Bool
    ) async -> Bool {
        let httpsOnly = BrowserSettings.shared.httpsOnly
        func refusal(_ knownHSTS: Bool?) -> CertificateExceptions.Refusal? {
            CertificateExceptions.refusal(
                for: url, problem: problem, certificate: certificate?.fingerprint, isPrivate: isPrivate,
                httpsOnly: httpsOnly, canEnd: WebKitRuntime.canEndNetworkProcess, knownHSTS: knownHSTS)
        }
        var found = refusal(false)
        if found == nil, let url { found = refusal(await CertificateSession.knownHSTS(url)) }
        if let found { Diagnostics.log(.navigation, "Visit This Website Anyway not offered: \(found)") }
        return found == nil
    }

    /// The second screen: what the exception means and how far it reaches, with Go Back first.
    /// Visit This Website Anyway accepts the certificate for the host and port and loads the page.
    private func confirmVisitAnyway(_ url: URL, certificate: ServerCertificate, in tab: BrowserTab) {
        guard tab === currentTab, presentedViewController == nil,
            let place = CertificateExceptions.Place(url)
        else { return }
        let host = URLResolver.displayHost(url)
        let address = url.port.map { "\(host):\($0)" } ?? host
        var lines: [String] = []
        if let summary = certificate.summary { lines.append(String(localized: "Certificate: \(summary)")) }
        lines.append(
            String(
                localized:
                    "Open it only if you know this device, such as a router, NAS or printer at home. Someone posing as \(host) could read and change what you send and see."
            ))
        lines.append(
            String(
                localized:
                    "This lasts for \(address) and this certificate until the app closes, you switch profiles or you clear website data. Private tabs never use it."
            ))
        let alert = UIAlertController(
            title: String(localized: "Visit This Website Anyway?"), message: lines.joined(separator: "\n\n"),
            preferredStyle: .alert)
        let goBack = UIAlertAction(title: String(localized: "Go Back"), style: .cancel)
        alert.addAction(goBack)
        alert.addAction(
            UIAlertAction(title: String(localized: "Visit This Website Anyway"), style: .destructive) {
                [weak tab] _ in
                guard let tab, !tab.isPrivate,
                    CertificateSession.exceptions.grant(certificate.fingerprint, at: place, isPrivate: tab.isPrivate)
                else { return }
                Diagnostics.log(.navigation, "Certificate exception for \(place.host):\(place.port)")
                tab.load(url)
            })
        alert.preferredAction = goBack
        present(alert, animated: true)
    }
}
