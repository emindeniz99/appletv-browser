//
//  PDFPromptView.swift
//  Browser
//
//  The screen a PDF arrives as, before the reader (docs/engine.md, PDFs): the file's name, the
//  host it came from and its size, with Open PDF and Back. CoreGraphics parses a PDF in the app's
//  own process, and a broken or crafted file can stop the app in there, so no page gets a file
//  into it without the user's choice. Open PDF is focused when the user's own click or load
//  brought the PDF, Back when the page sent it by itself. It covers the page as the error screen
//  does, on the same backdrop, and the remote's Back is Back.
//

import BrowserCore
import SwiftUI

struct PDFPromptView: View {
    let document: OpenDocument
    let isPrivate: Bool
    let onOpen: () -> Void
    let onBack: () -> Void

    private enum Field { case open, back }

    @FocusState private var focus: Field?

    private var name: String {
        PDFTitle.display(documentTitle: nil, suggestedFilename: document.suggestedFilename, url: document.address)
    }

    private var origin: String {
        let host = document.address.host(percentEncoded: false) ?? document.address.absoluteString
        let size = ByteCountFormatter.string(fromByteCount: Int64(document.byteCount), countStyle: .file)
        return String(localized: "A PDF from \(host), \(size)")
    }

    var body: some View {
        ZStack {
            (isPrivate ? Theme.color(.surfacePrivate) : Theme.backdrop).ignoresSafeArea()
            VStack(spacing: 28) {
                Image(systemName: "doc.richtext")
                    .font(.title)
                    .foregroundStyle(Theme.color(.secondary))
                    .accessibilityHidden(true)
                Text(name)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("pdf.prompt.name")
                Text(origin)
                    .font(.body)
                    .foregroundStyle(Theme.color(.secondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("pdf.prompt.origin")
                if !document.requestedByUser {
                    Text("The page opened this PDF by itself.")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("pdf.prompt.unasked")
                }
                HStack(spacing: 40) {
                    Button(action: onOpen) {
                        Label("Open PDF", systemImage: "doc.text")
                    }
                    .focused($focus, equals: .open)
                    .accessibilityIdentifier("pdf.open")
                    Button(action: onBack) {
                        Label("Back", systemImage: "chevron.backward")
                    }
                    .focused($focus, equals: .back)
                    .accessibilityIdentifier("pdf.back")
                }
                .padding(.top, 24)
            }
            .frame(maxWidth: CGFloat(SpacingToken.listColumn.value))
            .padding(.horizontal, StartPageGrid.safeSide)
        }
        .defaultFocus($focus, opening)
        // `defaultFocus` alone left Open PDF, the first button, focused in the tvOS 27.2 simulator:
        // the screen fades in and the browser asks for focus again once it shows (`setCover`), so
        // the choice is made again after the fade.
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            focus = opening
        }
    }

    /// Open PDF after the user's own click or load, Back when the page sent the PDF by itself.
    private var opening: Field { document.requestedByUser ? .open : .back }
}
