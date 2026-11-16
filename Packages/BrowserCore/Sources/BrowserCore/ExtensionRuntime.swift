//
//  ExtensionRuntime.swift
//  BrowserCore
//
//  The `chrome.*` (and, for Firefox builds, `browser.*`) layer the extension host puts in front
//  of an extension's code, and the user scripts that run its content scripts. Every call that
//  needs the app posts to one message handler that exists only in the extension's own content
//  world (content scripts) or in its hidden background page; the app answers by calling the
//  reply function in the same world and frame. Rules in docs/engine.md (Extensions).
//
//  Provided: runtime (id, getURL, getManifest, sendMessage, onMessage, connect, onConnect,
//  lastError, onInstalled, onStartup, openOptionsPage), storage.local and storage.sync (both on the
//  device) with onChanged, i18n, extension.getURL; in the background and the extension's own pages
//  also tabs.query/get/sendMessage/connect, alarms and declarativeNetRequest. Toolbar, shortcut, context-menu,
//  permission and font calls do nothing. Every other namespace a Chrome extension may name
//  throws an error that says it is not supported.
//

import Foundation

public enum ExtensionRuntime {
    /// Namespaces a Chrome or Firefox extension may call that the host does not provide: each
    /// becomes an object whose calls throw a clear error. Names not here stay undefined, so
    /// feature detection (`if (chrome.dom)`) still works.
    static let missingNamespaces = [
        "declarativeContent", "cookies", "downloads",
        "history", "bookmarks", "tabCapture", "management", "identity", "proxy", "privacy",
        "sessions", "topSites", "devtools", "offscreen", "sidePanel", "debugger", "system", "tts",
        "ttsEngine", "omnibox", "search", "pageCapture", "desktopCapture", "gcm", "power", "nativeMessaging",
        "readingList", "userScripts", "theme", "dns", "find", "sidebarAction", "contentSettings",
    ]

    /// What the shim needs to know about the extension.
    public struct Context: Sendable {
        public var id: String
        public var manifestJSON: String
        public var messages: ExtensionMessages
        public var uiLanguage: String
        /// What `i18n.getAcceptLanguages` answers: the language WebKit tells sites, as it sends it
        /// (`WebsiteLanguage.acceptLanguages`); empty answers the UI language.
        public var acceptLanguages: [String]
        /// The handler the shim posts to, in its world.
        public var handlerName: String
        /// The function the app calls to answer, and to deliver messages and storage changes.
        public var replyName: String
        public var isBackground: Bool
        public var isFirefoxBuild: Bool
        public var isPrivateTab: Bool
        /// One of the extension's own pages (its popup or options page): the background's API, in
        /// a page the user sees.
        public var isExtensionPage: Bool

        public init(
            id: String, manifestJSON: String, messages: ExtensionMessages, uiLanguage: String, handlerName: String,
            replyName: String, isBackground: Bool, isFirefoxBuild: Bool, isPrivateTab: Bool,
            isExtensionPage: Bool = false, acceptLanguages: [String] = []
        ) {
            self.id = id
            self.manifestJSON = manifestJSON
            self.messages = messages
            self.uiLanguage = uiLanguage
            self.acceptLanguages = acceptLanguages
            self.handlerName = handlerName
            self.replyName = replyName
            self.isBackground = isBackground
            self.isFirefoxBuild = isFirefoxBuild
            self.isPrivateTab = isPrivateTab
            self.isExtensionPage = isExtensionPage
        }
    }

    /// The address of a file of extension `id`.
    public static func url(id: String, path: String) -> String { "wbext://\(id)/\(path)" }

    public static let scheme = "wbext"

    /// The shim: defines `chrome` (and `browser`) once per world and frame.
    public static func shim(_ context: Context) -> String {
        let messages = context.messages.messages.mapValues { ["message": $0.message, "placeholders": $0.placeholders] }
        let messagesJSON = UserscriptRuntime.json(messages)
        let acceptJSON = UserscriptRuntime.json(
            context.acceptLanguages.isEmpty ? [context.uiLanguage] : context.acceptLanguages)
        return """
            (function () {
            if (window.chrome && window.chrome.runtime && window.chrome.runtime.__wb) { return; }
            var EXT = \(JavaScript.stringLiteral(context.id));
            var BASE = 'wbext://' + EXT + '/';
            var HANDLER = \(JavaScript.stringLiteral(context.handlerName));
            var REPLY = \(JavaScript.stringLiteral(context.replyName));
            var IS_BACKGROUND = \(context.isBackground);
            var IS_PRIVILEGED = IS_BACKGROUND || \(context.isExtensionPage);
            var manifest = \(context.manifestJSON);
            var messages = \(messagesJSON);
            var uiLanguage = \(JavaScript.stringLiteral(context.uiLanguage));
            var acceptLanguages = \(acceptJSON);
            var frame = Math.random().toString(36).slice(2) + Date.now().toString(36);
            var post = function (message) {
              message.frame = frame;
              message.frameUrl = String(location.href);
              message.top = window.top === window;
              try { window.webkit.messageHandlers[HANDLER].postMessage(message); return true; } catch (e) { return false; }
            };
            var pending = Object.create(null), nextCall = 1, lastError = null;
            var call = function (op, payload) {
              return new Promise(function (resolve, reject) {
                var id = nextCall++;
                pending[id] = { resolve: resolve, reject: reject };
                payload = payload || {};
                payload.op = op;
                payload.id = id;
                if (!post(payload)) { delete pending[id]; reject(new Error('The extension host is not available')); }
              });
            };
            // A Chrome-style API: a trailing callback gets the result (with runtime.lastError set
            // while it runs on failure); without one the call returns a promise.
            var api = function (run) {
              return function () {
                var args = Array.prototype.slice.call(arguments);
                var callback = typeof args[args.length - 1] === 'function' ? args.pop() : null;
                var promise;
                try { promise = Promise.resolve(run.apply(null, args)); } catch (e) { promise = Promise.reject(e); }
                if (!callback) { return promise; }
                promise.then(function (value) { callback(value); }, function (error) {
                  lastError = { message: String(error && error.message || error) };
                  try { callback(); } finally { lastError = null; }
                });
              };
            };
            var makeEvent = function () {
              var listeners = [];
              return {
                addListener: function (fn) { if (listeners.indexOf(fn) < 0) { listeners.push(fn); } },
                removeListener: function (fn) { var i = listeners.indexOf(fn); if (i >= 0) { listeners.splice(i, 1); } },
                hasListener: function (fn) { return listeners.indexOf(fn) >= 0; },
                hasListeners: function () { return listeners.length > 0; },
                _fire: function () { var args = arguments; return listeners.slice().map(function (fn) {
                  try { return fn.apply(null, args); } catch (e) { console.error(e); } }); }
              };
            };
            // The first call of each API the host lacks, or ignores, goes to the diagnostics log once.
            var reported = Object.create(null);
            var report = function (path, doesNothing) {
              if (reported[path]) { return; }
              reported[path] = true;
              post({ op: 'unsupported', name: String(path).slice(0, 120), ignored: doesNothing });
            };
            var unsupported = function (path) {
              report(path, false);
              return new Error(path + ' is not supported by this browser');
            };
            var missing = function (path) {
              return new Proxy(function () {}, {
                get: function (target, key) {
                  if (typeof key === 'symbol' || key === 'then' || key === 'toJSON') { return undefined; }
                  // Feature detection (`chrome.webRequest.OnBeforeSendHeadersOptions.hasOwnProperty('EXTRA_HEADERS')`)
                  // gets the real method and a false answer, not an error.
                  if (key in Object.prototype) { return Object.prototype[key]; }
                  return missing(path + '.' + String(key));
                },
                apply: function () { throw unsupported(path); }
              });
            };
            var ignored = function (path) {
              return new Proxy(function () {}, {
                get: function (target, key) {
                  if (typeof key === 'symbol' || key === 'then' || key === 'toJSON') { return undefined; }
                  if (key in Object.prototype) { return Object.prototype[key]; }
                  return ignored(path + '.' + String(key));
                },
                apply: function (target, self, args) {
                  report(path, true);
                  var callback = args.length && typeof args[args.length - 1] === 'function' ? args[args.length - 1] : null;
                  // A getter of a list answers an empty one (`commands.getAll`, `fontSettings.getFontList`):
                  // code maps over the answer.
                  var value = /(getAll|List)$/.test(path) ? [] : /contains$/.test(path) ? true : undefined;
                  if (callback && !/addListener$|removeListener$/.test(path)) { setTimeout(function () { callback(value); }, 0); return undefined; }
                  return /addListener$|removeListener$|hasListener$/.test(path) ? undefined : Promise.resolve(value);
                }
              });
            };
            var getMessage = function (name, substitutions) {
              if (name === '@@extension_id') { return EXT; }
              if (name === '@@ui_locale') { return uiLanguage.replace('-', '_'); }
              if (name === '@@bidi_dir') { return 'ltr'; }
              var entry = messages[String(name).toLowerCase()];
              if (!entry) { return ''; }
              var subs = substitutions == null ? [] : Array.isArray(substitutions) ? substitutions : [substitutions];
              var text = entry.message.replace(/\\$([a-zA-Z0-9_@]+)\\$/g, function (all, key) {
                return entry.placeholders[key.toLowerCase()] || '';
              });
              text = text.replace(/\\$(\\d)/g, function (all, n) { var v = subs[Number(n) - 1]; return v == null ? '' : String(v); });
              return text.replace(/\\$\\$/g, '$');
            };
            // An event the app sends (tabs and navigation): the first listener tells it to.
            var appEvents = Object.create(null);
            var appEvent = function (name) {
              var event = makeEvent(), add = event.addListener;
              event.addListener = function (fn) { add(fn); if (IS_BACKGROUND) { post({ op: 'listen', event: name }); } };
              appEvents[name] = event;
              return event;
            };
            var onMessage = makeEvent();
            var onConnect = makeEvent();
            var storageChanged = makeEvent();
            // Ports: each side keeps its own object under the same id; the app joins the two ends.
            var ports = Object.create(null), nextPort = 1;
            var makePort = function (id, name, sender) {
              var portMessage = makeEvent(), portDisconnect = makeEvent(), open = true;
              var port = {
                name: name,
                sender: sender,
                onMessage: portMessage,
                onDisconnect: portDisconnect,
                postMessage: function (message) {
                  if (!open) { throw new Error('Attempting to use a disconnected port object'); }
                  post({ op: 'portMessage', port: id, text: JSON.stringify(message === undefined ? null : message) });
                },
                disconnect: function () {
                  if (!open) { return; }
                  open = false;
                  delete ports[id];
                  post({ op: 'portDisconnect', port: id });
                }
              };
              ports[id] = { port: port, onMessage: portMessage, onDisconnect: portDisconnect, close: function () { open = false; } };
              return port;
            };
            var connect = function (tabId, info) {
              info = info || {};
              var id = frame + '-' + (nextPort++);
              var name = info.name == null ? '' : String(info.name);
              var port = makePort(id, name, undefined);
              post({ op: 'connect', port: id, name: name, tabId: tabId, frameId: info.frameId });
              return port;
            };
            var area = function (name) {
              var changed = makeEvent();
              var all = function () {
                return call('storage', { area: name, action: 'getAll' }).then(function (answer) {
                  var values = {};
                  Object.keys(answer.values || {}).forEach(function (k) { values[k] = JSON.parse(answer.values[k]); });
                  return values;
                });
              };
              var self = {
                get: api(function (keys) {
                  return all().then(function (values) {
                    var result = {};
                    if (keys == null) { Object.keys(values).forEach(function (k) { result[k] = values[k]; }); return result; }
                    if (typeof keys === 'string') { keys = [keys]; }
                    if (Array.isArray(keys)) { keys.forEach(function (k) { if (k in values) { result[k] = values[k]; } }); return result; }
                    Object.keys(keys).forEach(function (k) { result[k] = k in values ? values[k] : keys[k]; });
                    return result;
                  });
                }),
                set: api(function (items) {
                  var copy = {};
                  Object.keys(items || {}).forEach(function (k) { if (items[k] !== undefined) { copy[k] = JSON.stringify(items[k]); } });
                  return call('storage', { area: name, action: 'set', items: copy }).then(function () {});
                }),
                remove: api(function (keys) {
                  return call('storage', { area: name, action: 'remove', keys: typeof keys === 'string' ? [keys] : keys || [] }).then(function () {});
                }),
                clear: api(function () { return call('storage', { area: name, action: 'clear' }).then(function () {}); }),
                getBytesInUse: api(function () { return all().then(function (values) { return JSON.stringify(values).length; }); }),
                onChanged: changed,
                QUOTA_BYTES: \(ScriptStorageBudget.maxTotalBytes),
                QUOTA_BYTES_PER_ITEM: \(ScriptStorageBudget.maxValueBytes),
                MAX_ITEMS: \(ScriptStorageBudget.maxKeys),
                MAX_WRITE_OPERATIONS_PER_HOUR: 1800,
                MAX_WRITE_OPERATIONS_PER_MINUTE: 120
              };
              return self;
            };
            var storage = { local: area('local'), sync: area('sync'), session: area('session'), managed: area('managed'), onChanged: storageChanged };
            var runtime = {
              __wb: true,
              id: EXT,
              getURL: function (path) { return BASE + String(path || '').replace(/^\\/+/, ''); },
              getManifest: function () { return JSON.parse(JSON.stringify(manifest)); },
              sendMessage: function () {
                var args = Array.prototype.slice.call(arguments);
                var callback = typeof args[args.length - 1] === 'function' ? args.pop() : null;
                // (extensionId, message, options) or (message, options) or (message).
                if (args.length >= 2 && typeof args[0] === 'string' && args[0] === EXT) { args.shift(); }
                var promise = call('sendMessage', { message: JSON.stringify(args[0] === undefined ? null : args[0]) })
                  .then(function (answer) { return answer.text === undefined ? undefined : JSON.parse(answer.text); });
                if (!callback) { return promise; }
                promise.then(function (value) { callback(value); }, function (error) {
                  lastError = { message: String(error && error.message || error) };
                  try { callback(); } finally { lastError = null; }
                });
              },
              onMessage: onMessage,
              onMessageExternal: makeEvent(),
              onConnect: onConnect,
              onConnectExternal: makeEvent(),
              onInstalled: makeEvent(),
              onStartup: makeEvent(),
              onSuspend: makeEvent(),
              onUpdateAvailable: makeEvent(),
              setUninstallURL: api(function () {}),
              getPlatformInfo: api(function () { return { os: 'mac', arch: 'arm', nacl_arch: 'arm' }; }),
              // (extensionId, connectInfo), (connectInfo) or (): only this extension can be reached.
              connect: function () {
                var args = Array.prototype.slice.call(arguments);
                if (typeof args[0] === 'string') { args.shift(); }
                return connect(undefined, args[0]);
              },
              openOptionsPage: api(function () {
                if (!IS_PRIVILEGED) { throw new Error('runtime.openOptionsPage is not supported in content scripts'); }
                return call('openOptionsPage', {}).then(function () {});
              }),
              reload: function () { post({ op: 'reload' }); }
            };
            Object.defineProperty(runtime, 'lastError', { get: function () { return lastError || undefined; } });
            var i18n = {
              getMessage: getMessage,
              getUILanguage: function () { return uiLanguage; },
              getAcceptLanguages: api(function () { return acceptLanguages.slice(); }),
              detectLanguage: api(function () { throw unsupported('i18n.detectLanguage'); })
            };
            var tabs = {
              query: api(function (query) { return call('tabs', { action: 'query', query: query || {} }).then(function (a) { return a.tabs; }); }),
              get: api(function (id) { return call('tabs', { action: 'get', tabId: id }).then(function (a) { return a.tab; }); }),
              getCurrent: api(function () { return undefined; }),
              sendMessage: function (tabId, message) {
                var args = Array.prototype.slice.call(arguments, 2);
                var callback = typeof args[args.length - 1] === 'function' ? args.pop() : null;
                var options = args[0] || {};
                var promise = call('tabs', { action: 'sendMessage', tabId: tabId, message: JSON.stringify(message === undefined ? null : message),
                  frameId: options.frameId, documentId: options.documentId })
                  .then(function (answer) { return answer.text === undefined ? undefined : JSON.parse(answer.text); });
                if (!callback) { return promise; }
                promise.then(function (value) { callback(value); }, function (error) {
                  lastError = { message: String(error && error.message || error) };
                  try { callback(); } finally { lastError = null; }
                });
              },
              onRemoved: appEvent('tabs.onRemoved'), onUpdated: appEvent('tabs.onUpdated'),
              onActivated: appEvent('tabs.onActivated'), onCreated: appEvent('tabs.onCreated'), onReplaced: makeEvent(),
              onHighlighted: makeEvent(), onMoved: makeEvent(), onAttached: makeEvent(), onDetached: makeEvent(),
              onZoomChange: makeEvent(),
              TAB_ID_NONE: -1
            };
            ['duplicate', 'captureVisibleTab', 'move', 'highlight', 'discard', 'goBack', 'goForward', 'setZoom', 'getZoom',
             'detectLanguage'].forEach(function (name) {
              tabs[name] = api(function () { throw unsupported('tabs.' + name); });
            });
            tabs.connect = function (tabId, info) { return connect(Number(tabId), info); };
            // The calls added for scripting, menus, notifications, permissions and windows: one op,
            // the namespace and action, the arguments as JSON, the answer as JSON.
            var apiCall = function (ns, action, args) {
              return call('api', { ns: ns, action: action, args: JSON.stringify(args === undefined ? null : args) })
                .then(function (answer) { return answer.text === undefined ? undefined : JSON.parse(answer.text); });
            };
            tabs.create = api(function (properties) { return apiCall('tabs', 'create', properties || {}); });
            tabs.update = api(function (a, b) {
              var id = typeof a === 'number' ? a : undefined;
              return apiCall('tabs', 'update', { tabId: id, properties: (typeof a === 'number' ? b : a) || {} });
            });
            tabs.remove = api(function (ids) { return apiCall('tabs', 'remove', Array.isArray(ids) ? ids : [ids]).then(function () {}); });
            tabs.reload = api(function (a) { return apiCall('tabs', 'reload', { tabId: typeof a === 'number' ? a : undefined }).then(function () {}); });
            // A function's text as an expression: a method's shorthand (`run() {}`) is not one.
            var functionSource = function (fn) {
              var text = String(fn);
              if (/^(async\\s+)?function\\b/.test(text) || /^(async\\s*)?(\\(|[A-Za-z_$][\\w$]*\\s*=>)/.test(text)) { return text; }
              return /^async\\s/.test(text) ? 'async function ' + text.replace(/^async\\s+/, '') : 'function ' + text;
            };
            var inject = function (action, details) {
              details = details || {};
              var target = details.target || {};
              var args = { tabId: target.tabId, frameIds: target.frameIds, documentIds: target.documentIds,
                allFrames: !!target.allFrames, files: details.files, css: details.css, world: details.world };
              var fn = details.func || details['function'];
              if (typeof fn === 'function') { args.func = functionSource(fn); args.args = details.args || []; }
              return apiCall('scripting', action, args);
            };
            var scripting = {
              executeScript: api(function (details) { return inject('executeScript', details); }),
              insertCSS: api(function (details) { return inject('insertCSS', details).then(function () {}); }),
              removeCSS: api(function (details) { return inject('removeCSS', details).then(function () {}); }),
              registerContentScripts: api(function (list) { return apiCall('scripting', 'register', list || []).then(function () {}); }),
              updateContentScripts: api(function (list) { return apiCall('scripting', 'update', list || []).then(function () {}); }),
              getRegisteredContentScripts: api(function (filter) { return apiCall('scripting', 'getRegistered', filter && filter.ids || null); }),
              unregisterContentScripts: api(function (filter) { return apiCall('scripting', 'unregister', filter && filter.ids || null).then(function () {}); }),
              ExecutionWorld: { ISOLATED: 'ISOLATED', MAIN: 'MAIN' },
              StyleOrigin: { AUTHOR: 'AUTHOR', USER: 'USER' }
            };
            // MV2: tabs.executeScript([tabId,] details[, callback]) answers one result per frame.
            var tabsInject = function (action) {
              return function () {
                var args = Array.prototype.slice.call(arguments);
                var callback = typeof args[args.length - 1] === 'function' ? args.pop() : null;
                var tabId;
                if (args.length > 1 || typeof args[0] === 'number' || args[0] == null) { tabId = args.shift(); }
                var d = args[0] || {};
                var promise = apiCall('scripting', action, { tabId: tabId == null ? undefined : tabId, allFrames: !!d.allFrames,
                  frameIds: d.frameId != null ? [d.frameId] : undefined, code: d.code, files: d.file ? [d.file] : undefined })
                  .then(function (results) { return action === 'executeScript' ? (results || []).map(function (r) { return r.result; }) : undefined; });
                if (!callback) { return promise; }
                promise.then(function (value) { callback(value); }, function (error) {
                  lastError = { message: String(error && error.message || error) };
                  try { callback(); } finally { lastError = null; }
                });
              };
            };
            tabs.executeScript = tabsInject('executeScript');
            tabs.insertCSS = tabsInject('insertCSS');
            tabs.removeCSS = tabsInject('removeCSS');
            // There is one window, full screen, with every tab.
            var windowInfo = function (list) {
              return { id: 1, focused: true, top: 0, left: 0, width: 1920, height: 1080, incognito: false, type: 'normal',
                state: 'fullscreen', alwaysOnTop: false, tabs: list };
            };
            var populated = function (info) {
              return (info && info.populate ? tabs.query({}) : Promise.resolve(undefined)).then(windowInfo);
            };
            var windows = {
              get: api(function (id, info) { return populated(info); }),
              getCurrent: api(function (info) { return populated(info); }),
              getLastFocused: api(function (info) { return populated(info); }),
              getAll: api(function (info) { return populated(info).then(function (w) { return [w]; }); }),
              create: api(function (data) {
                data = data || {};
                var url = Array.isArray(data.url) ? data.url[0] : data.url;
                return (url ? apiCall('tabs', 'create', { url: url, active: true }) : Promise.resolve(null))
                  .then(function (tab) { return windowInfo(tab ? [tab] : []); });
              }),
              update: api(function () { return windowInfo(); }),
              remove: api(function () { throw unsupported('windows.remove'); }),
              onCreated: makeEvent(), onRemoved: makeEvent(), onFocusChanged: makeEvent(), onBoundsChanged: makeEvent(),
              WINDOW_ID_NONE: -1, WINDOW_ID_CURRENT: -2
            };
            // Menu items show under the extension's name in This Site; a press fires onClicked here.
            var menuClicked = makeEvent(), onclicks = Object.create(null), nextMenu = 1;
            var menuProperties = function (properties) {
              var copy = {};
              Object.keys(properties || {}).forEach(function (k) { if (typeof properties[k] !== 'function') { copy[k] = properties[k]; } });
              return copy;
            };
            var settle = function (promise, callback) {
              promise.then(function () { if (callback) { callback(); } }, function (error) {
                if (!callback) { return; }
                lastError = { message: String(error && error.message || error) };
                try { callback(); } finally { lastError = null; }
              });
            };
            var contextMenus = {
              create: function (properties, callback) {
                properties = properties || {};
                var id = properties.id != null ? properties.id : nextMenu++;
                var copy = menuProperties(properties);
                copy.id = id;
                if (typeof properties.onclick === 'function') { onclicks[String(id)] = properties.onclick; }
                settle(apiCall('contextMenus', 'create', copy), callback);
                return id;
              },
              update: api(function (id, properties) {
                if (properties && typeof properties.onclick === 'function') { onclicks[String(id)] = properties.onclick; }
                return apiCall('contextMenus', 'update', { id: id, properties: menuProperties(properties) }).then(function () {});
              }),
              remove: api(function (id) { delete onclicks[String(id)]; return apiCall('contextMenus', 'remove', { id: id }).then(function () {}); }),
              removeAll: api(function () { onclicks = Object.create(null); return apiCall('contextMenus', 'removeAll', {}).then(function () {}); }),
              refresh: api(function () {}),
              onClicked: menuClicked, onShown: makeEvent(), onHidden: makeEvent(),
              ACTION_MENU_TOP_LEVEL_LIMIT: 6,
              ContextType: { ALL: 'all', PAGE: 'page', FRAME: 'frame', SELECTION: 'selection', LINK: 'link', EDITABLE: 'editable',
                IMAGE: 'image', VIDEO: 'video', AUDIO: 'audio', ACTION: 'action', BROWSER_ACTION: 'browser_action', PAGE_ACTION: 'page_action' },
              ItemType: { NORMAL: 'normal', CHECKBOX: 'checkbox', RADIO: 'radio', SEPARATOR: 'separator' }
            };
            var notifications = {
              create: api(function (a, b) {
                var options = typeof a === 'string' ? b : a;
                return apiCall('notifications', 'create', { id: typeof a === 'string' ? a : '', title: String(options && options.title || ''),
                  message: String(options && options.message || '') });
              }),
              update: api(function () { return false; }),
              clear: api(function () { return true; }),
              getAll: api(function () { return {}; }),
              getPermissionLevel: api(function () { return 'granted'; }),
              onClicked: makeEvent(), onClosed: makeEvent(), onButtonClicked: makeEvent(), onShowSettings: makeEvent(),
              onPermissionLevelChanged: makeEvent(),
              TemplateType: { BASIC: 'basic', IMAGE: 'image', LIST: 'list', PROGRESS: 'progress' },
              PermissionLevel: { GRANTED: 'granted', DENIED: 'denied' }
            };
            var permissions = {
              request: api(function (p) { return apiCall('permissions', 'request', p || {}); }),
              contains: api(function (p) { return apiCall('permissions', 'contains', p || {}); }),
              getAll: api(function () { return apiCall('permissions', 'getAll', {}); }),
              remove: api(function (p) { return apiCall('permissions', 'remove', p || {}); }),
              addHostAccessRequest: api(function () {}),
              removeHostAccessRequest: api(function () {}),
              onAdded: makeEvent(), onRemoved: makeEvent()
            };
            var webNavigation = {
              onBeforeNavigate: appEvent('webNavigation.onBeforeNavigate'), onCommitted: appEvent('webNavigation.onCommitted'),
              onDOMContentLoaded: appEvent('webNavigation.onDOMContentLoaded'), onCompleted: appEvent('webNavigation.onCompleted'),
              onHistoryStateUpdated: appEvent('webNavigation.onHistoryStateUpdated'), onErrorOccurred: makeEvent(),
              onCreatedNavigationTarget: makeEvent(), onReferenceFragmentUpdated: makeEvent(), onTabReplaced: makeEvent(),
              getFrame: api(function (details) { return apiCall('webNavigation', 'getFrame', details || {}); }),
              getAllFrames: api(function (details) { return apiCall('webNavigation', 'getAllFrames', details || {}); })
            };
            // Someone watching a TV counts as active; the state never changes.
            var idle = {
              queryState: api(function () { return 'active'; }),
              setDetectionInterval: function () {},
              getAutoLockDelay: api(function () { return 0; }),
              onStateChanged: makeEvent(),
              IdleState: { ACTIVE: 'active', IDLE: 'idle', LOCKED: 'locked' }
            };
            // The toolbar button's onClicked works (This Site offers the button); its other calls do nothing.
            var actionClicked = makeEvent();
            var withClick = function (path) {
              var base = ignored(path);
              return new Proxy(base, { get: function (target, key) { return key === 'onClicked' ? actionClicked : base[key]; } });
            };
            var dnrCall = function (action, extra) { extra = extra || {}; extra.action = action; return call('dnr', extra); };
            var notProvided = function (name) {
              return api(function () { throw unsupported('declarativeNetRequest.' + name); });
            };
            var ruleFilter = function (filter) {
              return function (answer) {
                var rules = JSON.parse(answer.rules || '[]'), ids = filter && filter.ruleIds;
                return ids ? rules.filter(function (rule) { return ids.indexOf(rule.id) >= 0; }) : rules;
              };
            };
            var dnr = {
              updateDynamicRules: api(function (o) { o = o || {};
                return dnrCall('updateDynamic', { rules: JSON.stringify(o.addRules || []), removeIds: o.removeRuleIds || [] }).then(function () {}); }),
              getDynamicRules: api(function (filter) { return dnrCall('getDynamic').then(ruleFilter(filter)); }),
              updateSessionRules: api(function (o) { o = o || {};
                return dnrCall('updateSession', { rules: JSON.stringify(o.addRules || []), removeIds: o.removeRuleIds || [] }).then(function () {}); }),
              getSessionRules: api(function (filter) { return dnrCall('getSession').then(ruleFilter(filter)); }),
              updateEnabledRulesets: api(function (o) { o = o || {};
                return dnrCall('updateEnabled', { enable: o.enableRulesetIds || [], disable: o.disableRulesetIds || [] }).then(function () {}); }),
              getEnabledRulesets: api(function () { return dnrCall('getEnabled').then(function (a) { return a.ids || []; }); }),
              getAvailableStaticRuleCount: api(function () { return dnrCall('getAvailable').then(function (a) { return a.count; }); }),
              isRegexSupported: api(function (o) {
                return dnrCall('isRegex', { rules: String(o && o.regex || '') }).then(function (a) {
                  return a.problem ? { isSupported: false, reason: 'syntaxError' } : { isSupported: true }; }); }),
              setExtensionActionOptions: api(function () {}),
              getMatchedRules: notProvided('getMatchedRules'),
              testMatchOutcome: notProvided('testMatchOutcome'),
              onRuleMatchedDebug: makeEvent(),
              MAX_NUMBER_OF_DYNAMIC_RULES: \(DeclarativeNetRequest.maxDynamicRules),
              MAX_NUMBER_OF_SESSION_RULES: \(DeclarativeNetRequest.maxDynamicRules),
              MAX_NUMBER_OF_DYNAMIC_AND_SESSION_RULES: \(DeclarativeNetRequest.maxDynamicRules),
              GUARANTEED_MINIMUM_STATIC_RULES: \(DeclarativeNetRequest.maxStaticRules),
              MAX_NUMBER_OF_REGEX_RULES: \(DeclarativeNetRequest.maxRegexRules),
              MAX_NUMBER_OF_STATIC_RULESETS: 100,
              MAX_NUMBER_OF_ENABLED_STATIC_RULESETS: 50,
              DYNAMIC_RULESET_ID: '_dynamic',
              SESSION_RULESET_ID: '_session',
              RuleActionType: { BLOCK: 'block', REDIRECT: 'redirect', ALLOW: 'allow', UPGRADE_SCHEME: 'upgradeScheme',
                MODIFY_HEADERS: 'modifyHeaders', ALLOW_ALL_REQUESTS: 'allowAllRequests' },
              ResourceType: { MAIN_FRAME: 'main_frame', SUB_FRAME: 'sub_frame', STYLESHEET: 'stylesheet', SCRIPT: 'script',
                IMAGE: 'image', FONT: 'font', OBJECT: 'object', XMLHTTPREQUEST: 'xmlhttprequest', PING: 'ping',
                CSP_REPORT: 'csp_report', MEDIA: 'media', WEBSOCKET: 'websocket', WEBTRANSPORT: 'webtransport',
                WEBBUNDLE: 'webbundle', OTHER: 'other' },
              DomainType: { FIRST_PARTY: 'firstParty', THIRD_PARTY: 'thirdParty' },
              HeaderOperation: { APPEND: 'append', SET: 'set', REMOVE: 'remove' }
            };
            var timers = Object.create(null), onAlarm = makeEvent();
            var alarms = {
              create: function (name, info) {
                if (typeof name !== 'string') { info = name; name = ''; }
                info = info || {};
                alarms.clear(name);
                var delay = info.when ? Math.max(0, info.when - Date.now()) : (info.delayInMinutes != null ? info.delayInMinutes : info.periodInMinutes || 0) * 60000;
                var alarm = { name: name, scheduledTime: Date.now() + delay, periodInMinutes: info.periodInMinutes };
                var fire = function () {
                  alarm.scheduledTime = Date.now();
                  onAlarm._fire(alarm);
                  if (info.periodInMinutes) { timers[name].handle = setTimeout(fire, info.periodInMinutes * 60000); } else { delete timers[name]; }
                };
                timers[name] = { alarm: alarm, handle: setTimeout(fire, delay) };
                return Promise.resolve();
              },
              get: api(function (name) { var t = timers[name || '']; return t ? t.alarm : undefined; }),
              getAll: api(function () { return Object.keys(timers).map(function (k) { return timers[k].alarm; }); }),
              clear: api(function (name) { var t = timers[name || '']; if (!t) { return false; } clearTimeout(t.handle); delete timers[name || '']; return true; }),
              clearAll: api(function () { Object.keys(timers).forEach(function (k) { clearTimeout(timers[k].handle); delete timers[k]; }); return true; }),
              onAlarm: onAlarm
            };
            var chrome = {
              runtime: runtime, storage: storage, i18n: i18n,
              extension: { getURL: runtime.getURL, inIncognitoContext: \(context.isPrivateTab), isAllowedFileSchemeAccess: api(function () { return false; }),
                isAllowedIncognitoAccess: api(function () { return false; }), getBackgroundPage: function () { return null; } }
            };
            \(ExtensionManifest.ignoredNamespaces.sorted().map { "chrome.\($0) = ignored('\($0)');" }.joined(separator: "\n"))
            \(missingNamespaces.map { "chrome.\($0) = missing('\($0)');" }.joined(separator: "\n"))
            if (IS_PRIVILEGED) {
              chrome.tabs = tabs; chrome.alarms = alarms; chrome.declarativeNetRequest = dnr; chrome.scripting = scripting;
              chrome.windows = windows; chrome.contextMenus = contextMenus; chrome.notifications = notifications;
              chrome.permissions = permissions; chrome.webNavigation = webNavigation; chrome.idle = idle;
              chrome.action = withClick('action'); chrome.browserAction = withClick('browserAction');
              chrome.pageAction = withClick('pageAction');
              if (\(context.isFirefoxBuild)) { chrome.menus = contextMenus; }
            }
            if (!IS_PRIVILEGED) {
              chrome.tabs = missing('tabs');
              chrome.alarms = missing('alarms');
              chrome.declarativeNetRequest = missing('declarativeNetRequest');
            }
            Object.defineProperty(window, REPLY, { configurable: false, enumerable: false, value: function (kind, id, payload) {
              if (kind === 'reply') {
                var p = pending[id];
                if (!p) { return; }
                delete pending[id];
                if (payload && payload.error) { p.reject(new Error(payload.error)); } else { p.resolve(payload); }
              } else if (kind === 'message') {
                var responded = false, async = false;
                var respond = function (value) {
                  if (responded) { return; }
                  responded = true;
                  post({ op: 'respond', reply: id, text: value === undefined ? undefined : JSON.stringify(value) });
                };
                var message = JSON.parse(payload.text);
                onMessage._fire(message, payload.sender, respond).forEach(function (result) {
                  if (result === true) { async = true; }
                  else if (result && typeof result.then === 'function') { async = true; result.then(respond, function () { respond(); }); }
                });
                if (!async) { respond(); }
              } else if (kind === 'storage') {
                var changes = {};
                Object.keys(payload.changes).forEach(function (k) {
                  var c = payload.changes[k], change = {};
                  if (c.oldValue != null) { change.oldValue = JSON.parse(c.oldValue); }
                  if (c.newValue != null) { change.newValue = JSON.parse(c.newValue); }
                  changes[k] = change;
                });
                storageChanged._fire(changes, payload.area);
                if (storage[payload.area]) { storage[payload.area].onChanged._fire(changes); }
              } else if (kind === 'connect') {
                // No onConnect listener here: the opener's port closes with Chrome's error.
                if (!onConnect.hasListeners()) { post({ op: 'portDisconnect', port: payload.port, noListener: true }); return; }
                onConnect._fire(makePort(payload.port, payload.name, payload.sender));
              } else if (kind === 'portMessage') {
                var entry = ports[payload.port];
                if (entry) { entry.onMessage._fire(JSON.parse(payload.text), entry.port); }
              } else if (kind === 'portDisconnect') {
                var closing = ports[payload.port];
                if (!closing) { return; }
                delete ports[payload.port];
                closing.close();
                if (payload.error) { lastError = { message: payload.error }; }
                try { closing.onDisconnect._fire(closing.port); } finally { lastError = null; }
              } else if (kind === 'event') {
                var target = payload.name === 'installed' ? runtime.onInstalled : payload.name === 'startup' ? runtime.onStartup : null;
                if (target) { target._fire(payload.details || {}); }
                if (payload.name === 'menuClicked') {
                  var info = payload.details.info, onclick = onclicks[String(info.menuItemId)];
                  if (onclick) { try { onclick(info, payload.details.tab); } catch (e) { console.error(e); } }
                  menuClicked._fire(info, payload.details.tab);
                }
                if (payload.name === 'actionClicked') { actionClicked._fire(payload.details.tab); }
                var appEventTarget = appEvents[payload.name];
                if (appEventTarget) { appEventTarget._fire.apply(null, payload.details.args || []); }
              } else if (kind === 'awaitResult') {
                // A promise an injected function returned, in this world: its value goes to the app.
                Promise.resolve(payload).then(function (value) {
                  var text;
                  try { text = JSON.stringify({ v: value === undefined ? null : value }); } catch (e) { text = '{"v":null}'; }
                  post({ op: 'injected', call: id, text: text });
                }, function (error) { post({ op: 'injected', call: id, text: JSON.stringify({ e: String(error && error.message || error) }) }); });
              }
            } });
            window.chrome = chrome;
            \(context.isFirefoxBuild ? "window.browser = chrome;" : "")
            if (IS_PRIVILEGED) {
              var nativeFetch = window.fetch.bind(window);
              var decode = function (base64) {
                var binary = atob(base64 || ''), bytes = new Uint8Array(binary.length);
                for (var i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i); }
                return bytes;
              };
              // Cross-origin requests the extension's host permissions cover go through the app, as an
              // extension's would bypass CORS in Chrome; anything else is the page's own fetch.
              window.fetch = function (input, init) {
                var url;
                // A Request carries its address in `url`; a string or a URL object is the address.
                var address = input && typeof input === 'object' && typeof input.url === 'string' ? input.url : String(input);
                try { url = new URL(address, location.href); } catch (e) { return nativeFetch(input, init); }
                if (url.protocol !== 'http:' && url.protocol !== 'https:') { return nativeFetch(input, init); }
                init = init || {};
                var headers = {};
                if (init.headers) { new Headers(init.headers).forEach(function (v, k) { headers[k] = v; }); }
                return call('fetch', { url: String(url), method: String(init.method || 'GET'), headers: headers,
                  body: typeof init.body === 'string' ? init.body : null }).then(function (a) {
                  var response = new Response(a.status === 204 || a.status === 304 ? null : decode(a.base64),
                    { status: a.status, statusText: a.statusText || '', headers: a.headers || {} });
                  Object.defineProperty(response, 'url', { value: a.finalUrl });
                  return response;
                });
              };
              window.addEventListener('load', function () { post({ op: 'ready' }); });
            }
            if (!IS_BACKGROUND) {
              post({ op: 'hello' });
            }
            })();
            """
    }

    /// One content script file as its own user script in the extension's world. A frame the entry
    /// does not cover throws before the file's first statement runs, so its top-level declarations
    /// keep their meaning (wrapping it in a function or a block would change them).
    public static func contentFile(_ code: String, matcher: ScriptMatcher, allFrames: Bool) -> String {
        let guardLine =
            "if (!(\(matcher.javaScriptTest))(location.href)\(allFrames ? "" : " || window.top !== window")) { throw 'wb: not this frame'; }\n"
        // A leading "use strict" must stay the first statement.
        let trimmed = code.drop { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" || $0 == "\u{FEFF}" }
        for directive in ["\"use strict\";", "'use strict';"] where trimmed.hasPrefix(directive) {
            return directive + "\n" + guardLine + trimmed.dropFirst(directive.count)
        }
        return guardLine + code
    }

    /// A content script entry's CSS, added at document start where the entry runs.
    public static func contentCSS(_ css: String, matcher: ScriptMatcher, allFrames: Bool) -> String {
        """
        (function () {
          if (!(\(matcher.javaScriptTest))(location.href)\(allFrames ? "" : " || window.top !== window")) { return; }
          var add = function () {
            var root = document.head || document.documentElement;
            if (!root) { return false; }
            var style = document.createElement('style');
            style.textContent = \(JavaScript.stringLiteral(css));
            root.appendChild(style);
            return true;
          };
          if (!add()) {
            var observer = new MutationObserver(function () { if (add()) { observer.disconnect(); } });
            observer.observe(document, { childList: true, subtree: true });
          }
        })();
        """
    }

    /// The page the background runs in for `scripts` (MV2) or a service worker (MV3, approximated
    /// as a page; a module worker loads as a module script). A classic worker gets `importScripts`:
    /// the files it names as string literals (`imports`, `importedScripts`) load before it, in
    /// order, and any other call loads its files then, synchronously, as a worker would.
    public static func generatedBackgroundPage(
        scripts: [String], module: Bool = false, serviceWorker: Bool = false, imports: [String] = []
    ) -> String {
        func tag(_ path: String) -> String {
            "<script\(module ? " type=\"module\"" : "") src=\"/\(path.replacingOccurrences(of: "\"", with: "%22"))\"></script>"
        }
        var head = ""
        if serviceWorker, !module, let worker = scripts.first {
            let preloaded = UserscriptRuntime.json(imports).replacingOccurrences(of: "<", with: "\\u003c")
            let base = JavaScript.stringLiteral("/" + worker).replacingOccurrences(of: "<", with: "\\u003c")
            head =
                "<script>(function () { var loaded = Object.create(null); \(preloaded).forEach(function (p) { loaded[p] = true; });"
                + " var base = new URL(\(base), location.href);"
                + " self.importScripts = function () { for (var i = 0; i < arguments.length; i++) {"
                + " var url = new URL(String(arguments[i]), base), key = decodeURIComponent(url.pathname).replace(/^\\/+/, '');"
                + " if (loaded[key]) { continue; }"
                + " var xhr = new XMLHttpRequest(); xhr.open('GET', url.href, false); xhr.send();"
                + " if (xhr.status !== 200 && xhr.status !== 0 || !xhr.responseText) { throw new DOMException('Failed to load ' + url.href, 'NetworkError'); }"
                + " loaded[key] = true; (0, eval)(xhr.responseText); } }; })();</script>"
                + imports.map(tag).joined()
        }
        return
            "<!doctype html><html><head><meta charset=\"utf-8\"></head><body>\(head)\(scripts.map(tag).joined())</body></html>"
    }

    /// The files a classic service worker's code names in `importScripts` as string literals, in
    /// order, as paths in the archive (relative ones from the worker's folder).
    public static func importedScripts(in code: String, worker: String) -> [String] {
        guard let call = try? NSRegularExpression(pattern: #"\bimportScripts\s*\(([^()]*)\)"#),
            let literal = try? NSRegularExpression(pattern: #"^\s*["']([^"'\\]+)["']\s*,?"#)
        else { return [] }
        let folder = worker.split(separator: "/").dropLast().map(String.init)
        var paths: [String] = []
        for match in call.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let range = Range(match.range(at: 1), in: code) else { continue }
            var arguments = String(code[range])
            while let found = literal.firstMatch(in: arguments, range: NSRange(arguments.startIndex..., in: arguments)),
                let whole = Range(found.range, in: arguments), let name = Range(found.range(at: 1), in: arguments)
            {
                let path = String(arguments[name])
                arguments.removeSubrange(whole)
                var parts = path.hasPrefix("/") ? [] : folder
                for part in path.split(separator: "/") {
                    if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(String(part)) }
                }
                let resolved = parts.joined(separator: "/")
                if !resolved.isEmpty, !paths.contains(resolved), !resolved.contains("://") { paths.append(resolved) }
            }
        }
        return paths
    }

    /// The script the app runs to call the shim's reply function.
    public static func deliver(_ reply: String, kind: String, id: Int, payload: Any) -> String {
        "(function(){var f=window[\(JavaScript.stringLiteral(reply))];if(f){f(\(JavaScript.stringLiteral(kind)),\(id),\(UserscriptRuntime.json(["p": payload])).p);}})();"
    }
}
