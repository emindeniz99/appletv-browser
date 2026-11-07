// Prints the interop vectors SecretBoxTests and RemotePairingTests hold, made by the vendored
// tweetnacl-js (the file the panel loads), so the Swift port is checked against the JS it talks to:
//   node scripts/remote/vectors.cjs
'use strict';
const path = require('path');
const nacl = require(path.join(__dirname, '../../Packages/BrowserCore/Sources/BrowserRemote/Panel/nacl.js'));

const hex = (bytes) => Buffer.from(bytes).toString('hex');
const range = (start, count) => Uint8Array.from({ length: count }, (_, i) => (start + i) & 0xff);
const utf8 = (text) => new Uint8Array(Buffer.from(text, 'utf8'));
const b64url = (bytes) => Buffer.from(bytes).toString('base64url');

const key = range(0, 32);
const nonce = range(100, 24);
const messages = [
  '',
  'a',
  '{"ch":"AAAAAAAAAAAAAAAAAAAAAA==","dx":3,"dy":-2,"n":1,"t":"m"}',
  'x'.repeat(16),
  'Türkçe ğüşiöç — ünicode',
  'z'.repeat(1000),
];
const boxes = messages.map((m) => ({ message: m, box: hex(nacl.secretbox(utf8(m), nonce, key)) }));

// NaCl's own secretbox test (tests/secretbox.c), to show nacl.js and the port agree with NaCl.
const naclKey = Buffer.from('1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389', 'hex');
const naclNonce = Buffer.from('69696ee955b62b73cd62bda875fc73d68219e0036b7a0b37', 'hex');
const naclMessage = Buffer.from(
  'be075fc53c81f2d5cf141316ebeb0c7b5228c52a4c62cbd44b66849b64244ffce5ecbaaf33bd751a1ac728d45e6c6129' +
  '6cdc3c01233561f41db66cce314adb310e3be8250c46f06dceea3a7fa1348057e2f6556ad6b1318a024a838f21af1fde' +
  '048977eb48f59ffd4924ca1c60902e52f0a089bc76897040e082f937763848645e0705', 'hex');
const naclBox = hex(nacl.secretbox(new Uint8Array(naclMessage), new Uint8Array(naclNonce), new Uint8Array(naclKey)));

const secret = range(1, 32);
const derive = (label) => nacl.hash(new Uint8Array([...utf8(label), ...secret]));
console.log(JSON.stringify({
  key: hex(key), nonce: hex(nonce), boxes,
  nacl: { box: naclBox },
  pairing: {
    secret: hex(secret),
    fragment: b64url(secret),
    key: hex(derive('tvremote/v1/key').slice(0, 32)),
    token: b64url(derive('tvremote/v1/token').slice(0, 18)),
  },
}, null, 2));
