import Foundation
import Runestone
import TreeSitterBashRunestone
import TreeSitterCPPRunestone
import TreeSitterCRunestone
import TreeSitterCSSRunestone
import TreeSitterGoRunestone
import TreeSitterHTMLRunestone
import TreeSitterJSONRunestone
import TreeSitterJavaRunestone
import TreeSitterJavaScriptRunestone
import TreeSitterLuaRunestone
import TreeSitterMarkdownRunestone
import TreeSitterObjectiveCRunestone
import TreeSitterPHPRunestone
import TreeSitterPythonRunestone
import TreeSitterRubyRunestone
import TreeSitterRustRunestone
import TreeSitterSCSSRunestone
import TreeSitterSQLRunestone
import TreeSitterSwiftRunestone
import TreeSitterTOMLRunestone
import TreeSitterTSXRunestone
import TreeSitterTypeScriptRunestone
import TreeSitterYAMLRunestone

enum LanguageRegistry {
    static func treeSitterLanguage(for filename: String) -> TreeSitterLanguage? {
        let lower = filename.lowercased()
        let ext = (lower as NSString).pathExtension

        if lower == "makefile" || lower == "gnumakefile" {
            return .bash
        }

        switch ext {
        case "swift":
            return .swift
        case "py":
            return .python
        case "js", "mjs", "cjs", "jsx":
            return .javaScript
        case "ts", "mts":
            return .typeScript
        case "tsx":
            return .tsx
        case "html", "htm":
            return .html
        case "css":
            return .css
        case "scss":
            return .scss
        case "c", "h":
            return .c
        case "cpp", "cc", "cxx", "hpp":
            return .cpp
        case "m", "mm", "xm", "x":
            return .objectiveC
        case "json":
            return .json
        case "yml", "yaml":
            return .yaml
        case "sh", "bash", "zsh":
            return .bash
        case "go":
            return .go
        case "rs":
            return .rust
        case "lua":
            return .lua
        case "rb":
            return .ruby
        case "php":
            return .php
        case "java":
            return .java
        case "sql":
            return .sql
        case "md", "markdown":
            return .markdown
        case "toml":
            return .toml
        default:
            return nil
        }
    }

    static func iconName(for filename: String, isDirectory: Bool) -> String {
        if isDirectory { return "folder.fill" }
        let lower = filename.lowercased()
        let ext = (lower as NSString).pathExtension
        switch ext {
        case "swift": return "swift"
        case "py": return "terminal.fill"
        case "js", "ts", "jsx", "tsx": return "curlybraces"
        case "html", "htm": return "globe"
        case "css", "scss": return "paintbrush"
        case "c", "cpp", "h", "hpp", "m", "mm", "xm", "x": return "cpu"
        case "json", "yml", "yaml", "toml": return "gearshape"
        case "md": return "doc.richtext"
        case "sh", "bash", "zsh": return "apple.terminal"
        default: return "doc.text"
        }
    }

    static func iconColorName(for filename: String, isDirectory: Bool) -> String {
        if isDirectory { return "yellow" }
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return "orange"
        case "py": return "blue"
        case "js", "ts": return "yellow"
        case "html": return "red"
        case "css": return "cyan"
        case "c", "cpp", "xm", "x": return "purple"
        case "json", "yml", "yaml": return "green"
        default: return "secondary"
        }
    }
}
