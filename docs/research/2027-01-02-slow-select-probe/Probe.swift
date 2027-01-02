// A bare app that shows one control and prints what a Select does to it, to tell tvOS's own behaviour
// from the browser's (docs/bugs/2027-01-02-slow-select-ignored.md). Built by build.sh together with the
// browser's SlowSelect.swift; run by run.sh. Launch arguments:
//   -kind <name>      the control, the cases below
//   -fix none|slowselect|nomenu   nothing, the browser's recognizer, or the list's menu interaction removed
//   -during <seconds> for cover, focus-move and row-gone: how long after Select went down it happens

import SwiftUI
import UIKit

let arguments = UserDefaults.standard
let kind = arguments.string(forKey: "kind") ?? "form-button"
let fix = arguments.string(forKey: "fix") ?? "none"
func note(_ text: String) { FileHandle.standardError.write(Data("PROBE \(text)\n".utf8)) }
func act() { note("ACTION") }

@Observable final class Press {
    static let shared = Press()
    var downs = 0
}

// MARK: The controls

struct Plain: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.padding(30).background(.gray) }
}

struct Controls: View {
    @State private var on = false
    var body: some View {
        switch kind {
        case "form-button": Form { Button("A", action: act) }
        case "form-toggle": Form { Toggle("A", isOn: $on).onChange(of: on, act) }
        case "form-link": NavigationStack { Form { NavigationLink("A") { Text("B").onAppear(perform: act) } } }
        case "list-button": List { Button("A", action: act) }
        case "list-menu": List { Button("A", action: act).contextMenu { Button("X") {} } }
        case "list-beside-menu": List { Button("A", action: act); Button("M") {}.contextMenu { Button("X") {} } }
        case "list-empty-menu": List { Button("A", action: act).contextMenu { if on { Button("X") {} } } }
        case "list-inner": List { HStack { Button("A", action: act).buttonStyle(Plain()); Button("B", action: act).buttonStyle(Plain()) } }
        case "button": Button("A", action: act)
        case "button-style": Button("A", action: act).buttonStyle(Plain())
        case "button-menu": Button("A", action: act).buttonStyle(Plain()).contextMenu { Button("X") {} }
        case "button-beside-menu":
            VStack { Button("A", action: act).buttonStyle(Plain()); Button("M") {}.buttonStyle(Plain()).contextMenu { Button("X") {} } }
        case "button-empty-menu": Button("A", action: act).buttonStyle(Plain()).contextMenu { if on { Button("X") {} } }
        case "cover", "focus-move", "row-gone": Changing()
        default: Text("no such kind")
        }
    }
}

/// Something happens while Select is down on row 1.
struct Changing: View {
    @State private var isCovered = false
    @State private var rows = [1, 2, 3]
    @FocusState private var focused: Int?
    private let press = Press.shared
    var body: some View {
        List { ForEach(rows, id: \.self) { row in Button("Row \(row)") { note("ACTION row \(row)") }.focused($focused, equals: row) } }
            .defaultFocus($focused, 1)
            .onChange(of: press.downs) { _, downs in
                guard downs == 1 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + arguments.double(forKey: "during")) {
                    note("now: \(kind)")
                    switch kind {
                    case "cover": isCovered = true
                    case "focus-move": focused = 2
                    default: rows = [2, 3]
                    }
                }
            }
            .fullScreenCover(isPresented: $isCovered) { List { Button("New") { note("ACTION new screen") } } }
    }
}

class Table: UITableViewController {
    override func tableView(_ table: UITableView, numberOfRowsInSection section: Int) -> Int { 3 }
    override func tableView(_ table: UITableView, cellForRowAt row: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.textLabel?.text = "\(row.row)"
        return cell
    }
    override func tableView(_ table: UITableView, didSelectRowAt row: IndexPath) { act() }
}

/// As SwiftUI's lists: the delegate answers for menus, with none.
final class TableWithoutMenus: Table {
    override func tableView(
        _ table: UITableView, contextMenuConfigurationForRowAt row: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        note("asked for a menu")
        return nil
    }
}

final class ButtonScreen: UIViewController {
    override func viewDidLoad() {
        let button = UIButton(type: .system, primaryAction: UIAction(title: "A") { _ in act() })
        button.frame = CGRect(x: 300, y: 300, width: 400, height: 100)
        view.addSubview(button)
    }
}

final class AlertScreen: UIViewController {
    override func viewDidAppear(_ animated: Bool) { ask() }
    private func ask() {
        let alert = UIAlertController(title: "T", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "A", style: .default) { [weak self] _ in
            act()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.ask() }
        })
        present(alert, animated: false)
    }
}

// MARK: What it prints

/// Prints each Select; recognizes nothing.
final class Observer: UIGestureRecognizer {
    private var began: TimeInterval = 0
    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        cancelsTouchesInView = false
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        began = presses.first!.timestamp
        note("Select down on \(presses.first!.responder.map { "\(type(of: $0))" } ?? "nothing")")
        Press.shared.downs += 1
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses, "up") }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(presses, "cancelled") }
    private func finish(_ presses: Set<UIPress>, _ how: String) {
        note(String(format: "Select \(how) after %.2f s", presses.first!.timestamp - began))
        state = .failed
    }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// The states of the Select recognizers around the focused item.
final class States: NSObject {
    static let shared = States()
    func watch(_ window: UIWindow) {
        var next = UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView
        while let view = next {
            next = view.superview
            for recognizer in view.gestureRecognizers ?? [] where recognizer.allowedPressTypes.contains(4) {
                note("on \(type(of: view)): \(type(of: recognizer)) \(recognizer.name ?? "")")
                recognizer.addTarget(self, action: #selector(changed(_:)))
            }
            for case let menu as UIContextMenuInteraction in view.interactions {
                note("on \(type(of: view)): UIContextMenuInteraction")
                if fix == "nomenu" { view.removeInteraction(menu) }
            }
        }
    }
    @objc private func changed(_ recognizer: UIGestureRecognizer) {
        note("  \(type(of: recognizer)) state \(recognizer.state.rawValue)")
    }
}

// MARK: The app

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        self.window = window
        window.rootViewController =
            switch kind {
            case "table": Table(style: .grouped)
            case "table-nil-menus": TableWithoutMenus(style: .grouped)
            case "uibutton": ButtonScreen()
            case "alert": AlertScreen()
            default: UIHostingController(rootView: Controls())
            }
        window.makeKeyAndVisible()
        window.addGestureRecognizer(Observer())
        if fix == "slowselect" { SlowSelect.start(in: window) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            States.shared.watch(window)
            note("READY")
        }
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
