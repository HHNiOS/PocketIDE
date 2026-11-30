import SwiftUI
import UIKit
import Runestone
import TreeSitterLanguages

struct CodeEditorView: UIViewRepresentable {
    @Binding var text: String
    var filename: String
    var isEditable: Bool = true
    var onSave: (() -> Void)?
    var onRun: (() -> Void)?

    func makeUIView(context: Context) -> TextView {
        let textView = TextView()
        textView.backgroundColor = UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1.0)
        textView.showLineNumbers = true
        textView.isLineWrappingEnabled = false
        textView.isEditable = isEditable
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.lineSelectionDisplayType = .line
        textView.kern = 0.2
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        textView.editorDelegate = context.coordinator

        applyState(to: textView, text: text, filename: filename)
        context.coordinator.loadedFilename = filename

        let accessory = KeyAccessoryToolbar(textView: textView, onSave: onSave, onRun: onRun)
        textView.inputAccessoryView = accessory

        return textView
    }

    func updateUIView(_ uiView: TextView, context: Context) {
        if uiView.text != text || context.coordinator.loadedFilename != filename {
            applyState(to: uiView, text: text, filename: filename)
            context.coordinator.loadedFilename = filename
        }
        uiView.isEditable = isEditable
    }

    private func applyState(to textView: TextView, text: String, filename: String) {
        let theme = DarkIDETheme()
        if let lang = LanguageRegistry.treeSitterLanguage(for: filename) {
            textView.setState(TextViewState(text: text, theme: theme, language: lang))
        } else {
            textView.setState(TextViewState(text: text, theme: theme))
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, TextViewDelegate {
        var parent: CodeEditorView
        var loadedFilename: String = ""

        init(_ parent: CodeEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: TextView) {
            parent.text = textView.text
        }
    }
}

final class DarkIDETheme: Theme {
    let font: UIFont = .monospacedSystemFont(ofSize: 13.5, weight: .regular)
    let textColor: UIFontColor = UIColor(white: 0.90, alpha: 1.0)
    let gutterBackgroundColor: UIColor = UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0)
    let gutterHairlineColor: UIColor = UIColor(white: 0.20, alpha: 1.0)
    let gutterHairlineWidth: CGFloat = 0.5
    let lineNumberColor: UIColor = UIColor(white: 0.45, alpha: 1.0)
    let lineNumberFont: UIFont = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
    let selectedLineBackgroundColor: UIColor = UIColor(white: 1.0, alpha: 0.05)
    let selectedLinesLineNumberColor: UIColor = UIColor(white: 0.85, alpha: 1.0)
    let selectedLinesGutterBackgroundColor: UIColor = UIColor(white: 1.0, alpha: 0.04)
    let invisibleCharactersColor: UIColor = UIColor(white: 0.30, alpha: 1.0)
    let pageGuideHairlineColor: UIColor = UIColor(white: 0.20, alpha: 1.0)
    let pageGuideBackgroundColor: UIColor = UIColor(white: 1.0, alpha: 0.02)
    let markedTextBackgroundColor: UIColor = UIColor.systemBlue.withAlphaComponent(0.2)

    typealias UIFontColor = UIColor

    func textColor(for highlightName: String) -> UIColor? {
        switch highlightName {
        case "keyword", "keyword.return", "keyword.function", "keyword.operator", "include":
            return UIColor(red: 0.78, green: 0.47, blue: 0.86, alpha: 1.0)
        case "string", "string.special":
            return UIColor(red: 0.60, green: 0.76, blue: 0.47, alpha: 1.0)
        case "comment":
            return UIColor(white: 0.48, alpha: 1.0)
        case "function", "function.builtin", "method":
            return UIColor(red: 0.38, green: 0.68, blue: 0.94, alpha: 1.0)
        case "type", "type.builtin", "constructor", "tag":
            return UIColor(red: 0.90, green: 0.75, blue: 0.48, alpha: 1.0)
        case "number", "constant", "constant.builtin", "boolean":
            return UIColor(red: 0.82, green: 0.60, blue: 0.40, alpha: 1.0)
        case "property", "attribute", "variable.builtin":
            return UIColor(red: 0.88, green: 0.42, blue: 0.46, alpha: 1.0)
        default:
            return nil
        }
    }
}

final class KeyAccessoryToolbar: UIInputView {
    private weak var targetTextView: TextView?
    private let onSave: (() -> Void)?
    private let onRun: (() -> Void)?

    private let snippets: [(label: String, insert: String)] = [
        ("Tab", "    "),
        ("{", "{"),
        ("}", "}"),
        ("(", "("),
        (")", ")"),
        ("[", "["),
        ("]", "]"),
        ("=", "="),
        (";", ";"),
        ("\"", "\""),
        ("->", "->"),
        ("Undo", "__UNDO__"),
        ("Save", "__SAVE__"),
        ("Run", "__RUN__")
    ]

    init(textView: TextView, onSave: (() -> Void)?, onRun: (() -> Void)?) {
        self.targetTextView = textView
        self.onSave = onSave
        self.onRun = onRun
        super.init(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 42), inputViewStyle: .keyboard)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (index, item) in snippets.enumerated() {
            var config = UIButton.Configuration.filled()
            config.title = item.label
            config.baseForegroundColor = .white
            if item.label == "Run" {
                config.baseBackgroundColor = UIColor.systemGreen.withAlphaComponent(0.75)
            } else if item.label == "Save" {
                config.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.75)
            } else {
                config.baseBackgroundColor = UIColor(white: 0.22, alpha: 1.0)
            }
            config.cornerStyle = .medium
            config.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
                return outgoing
            }
            let btn = UIButton(configuration: config)
            btn.tag = index
            btn.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            stack.addArrangedSubview(btn)
        }

        scroll.addSubview(stack)
        addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
        ])
    }

    @objc private func handleTap(_ sender: UIButton) {
        let item = snippets[sender.tag]
        switch item.insert {
        case "__SAVE__":
            onSave?()
        case "__RUN__":
            onRun?()
        case "__UNDO__":
            targetTextView?.undoManager?.undo()
        default:
            targetTextView?.insertText(item.insert)
        }
    }
}
