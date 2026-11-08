# HTTP sign-in and certificate errors showed nothing useful

Status: fixed (20e1f07)

Found in the comparison (C24, two user requests to another tvOS browser).
A site behind HTTP Basic or Digest authentication showed only the
server's 401 text, and a page with a certificate WebKit refused ended in a
three-second toast with the system's error text over a blank tab.

Cause: the navigation delegate had no
`webView:didReceiveAuthenticationChallenge:completionHandler:`, so WebKit
went on without credentials, and a TLS failure fell through to the
generic error toast. Reproduced by `PlayerAndSignIn.testBasicSignIn`,
`testDigestSignInAsksAgainAfterAWrongPassword` (no prompt) and
`testCertificateErrorNamesTheHost` (no screen), against the test server's
`/auth/basic`, `/auth/digest` and its self-signed HTTPS port.

Fixed in the commit that adds `HTTPSignIn`: a Basic or Digest challenge
from the page's own host asks for a user name and password with the TV
keyboard (a challenge from another host, such as a frame or an image,
goes on without asking); a wrong password asks again, three times at
most. The credential goes to WebKit for the session only, in the tab's
own data store, so a private tab's ends with the private store; the
browser stores and logs neither. The certificate check stays WebKit's: a
refused certificate stops the load, the tab stays on what it showed, and
"This Connection Is Not Secure" names the host and what failed, with Go
Back only. There is no way to open such a page anyway; the app has no
policy for one ([`engine.md`](../engine.md#sign-in-and-certificates)).
