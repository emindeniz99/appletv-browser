# A secure session's refusal after its first message never reached the loader

Status: fixed (30740cf)

Found on 2026-11-16 by the checks added to `e2e-secure.mts` with the
secure transport's proof ([`design/2026-11-16-loader-transport-security.md`](../design/2026-11-16-loader-transport-security.md)).
A page's WebTransport client sent the token alone, got the TV's
challenge, sent a wrong proof, and read nothing more: no
`{"t":"close","code":4401}`, a failed read, and a `closed` promise that
rejected with no code. The TV's log said it had refused the proof.

Cause: the TV sent the close message and the stream's FIN in one send. On
a stream that had already carried a message (here the challenge), WebKit
(the WKWebView on the Mac that plays the phone) dropped the message and
failed the read; on a stream whose first message was the refusal (an
unknown token at `auth`) it read the code. The loader then took the
refusal for a lost connection and retried with backoff, and every retry
counted as a failed pairing. The same send also ends a session with 4429
after an enrolment and with 4401 for a connected phone that is removed, so
those codes were probably lost too; that was not measured.

Fix: the message goes alone; half a second later the TV ends the stream
and closes the session (`RemoteServer.close`). The e2e checks now need
`close 4401` after the challenge, and the loader opened from a link that
pins a foreign hash shows "doesn't match the TV's certificate" and keeps
its pairing (4409). Not checked in Safari on an iPhone.
