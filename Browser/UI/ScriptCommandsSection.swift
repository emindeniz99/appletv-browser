//
//  ScriptCommandsSection.swift
//  Browser
//
//  This Site's "Script Commands": what the page's userscripts registered with
//  GM_registerMenuCommand, one button each, run on select. Hidden when there are none.
//

import SwiftUI

struct ScriptCommandsSection: View {
    let commands: [UserscriptHost.Command]
    let run: (UserscriptHost.Command) -> Void

    var body: some View {
        if !commands.isEmpty {
            Section {
                ForEach(commands) { command in
                    Button {
                        run(command)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(command.title)
                            Text(command.scriptName).font(.caption).foregroundStyle(Theme.color(.secondary))
                        }
                    }
                }
            } header: {
                FormNote {
                    Text("Script Commands")
                }
            } footer: {
                FormNote {
                    Text("What this page's userscripts offer in their menus. A command may open one tab.")
                }
            }
        }
    }
}
