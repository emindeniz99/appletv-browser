//
//  ExtensionCommandsSection.swift
//  Browser
//
//  This Site's "Extension Commands": the items extensions put in menus (`contextMenus`) for this
//  page, and the toolbar buttons of extensions that have no popup, under each extension's name.
//  A press closes the panel and the extension hears it (`ExtensionHost.run`). Hidden when there are
//  none.
//

import SwiftUI

struct ExtensionCommandsSection: View {
    let commands: [ExtensionHost.Command]
    let run: (ExtensionHost.Command) -> Void

    var body: some View {
        if !commands.isEmpty {
            Section {
                ForEach(commands) { command in
                    Button {
                        run(command)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(command.title)
                                Text(command.extensionName).font(.caption).foregroundStyle(Theme.color(.secondary))
                            }
                            Spacer()
                            if command.checked == true { Image(systemName: "checkmark") }
                        }
                    }
                    .disabled(!command.enabled)
                }
            } header: {
                FormNote {
                    Text("Extension Commands")
                }
            } footer: {
                FormNote {
                    Text(
                        "What this page's extensions put in their menus, and their toolbar buttons. A press lets the extension reach this page until it loads another."
                    )
                }
            }
        }
    }
}
